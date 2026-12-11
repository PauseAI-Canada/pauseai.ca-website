defmodule PauseAiCa.Outreach.HistoricalImport do
  @moduledoc "Explicit, administrator-confirmed historical mail intake without delivery or notification."
  import Ecto.Query
  alias PauseAiCa.{Repo, Volunteers}
  alias PauseAiCa.Outreach.{Mailboxes, Access}
  alias PhoenixCRM.{Conversations, Conversation, Message, Address, Person}
  alias PhoenixMailWorkflow.HistoricalEmail

  @legacy_source_limit 5_000_000
  @maximum_source_limit 10_000_000

  def source_limit do
    if Code.ensure_loaded?(HistoricalEmail) and
         function_exported?(HistoricalEmail, :max_source_bytes, 0) do
      case apply(HistoricalEmail, :max_source_bytes, []) do
        bytes when is_integer(bytes) and bytes > 0 -> min(bytes, @maximum_source_limit)
        _ -> @legacy_source_limit
      end
    else
      @legacy_source_limit
    end
  end

  def preview(scope, mailbox_ref, raw) do
    with true <- Volunteers.superadmin?(scope),
         {:ok, mailbox} <- Mailboxes.fetch(scope, mailbox_ref),
         :ok <- validate_source(raw),
         {:ok, message} <- HistoricalEmail.parse(raw) do
      rows = message |> participants() |> match_contacts()
      existing = find_existing(mailbox.id, message.rfc_message_id)

      {:ok,
       %{
         message: message,
         contacts: rows,
         mailbox: mailbox,
         existing: existing,
         match_fingerprint: match_fingerprint(rows)
       }}
    else
      false -> {:error, :unauthorized}
      error -> error
    end
  end

  def confirm(scope, mailbox_ref, raw, expected_matches, context) do
    with {:ok, preview} <- preview(scope, mailbox_ref, raw),
         true <- preview.match_fingerprint == expected_matches,
         true <- is_binary(context) and String.length(context) <= 200 do
      Repo.transaction(fn ->
        Access.lock!(scope, mailbox_ref)
        if not Volunteers.superadmin?(scope), do: Repo.rollback(:unauthorized)

        case Conversations.with_mailbox_lock(Repo, mailbox_ref, fn ->
               record!(scope, preview, raw, String.trim(context))
             end) do
          {:ok, result} -> result
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    else
      false -> {:error, :preview_changed}
      error -> error
    end
  end

  defp record!(scope, preview, raw, context) do
    message = preview.message

    case find_existing(preview.mailbox.id, message.rfc_message_id) do
      nil ->
        insert!(scope, preview, raw, context)

      existing ->
        if same_source?(existing, raw),
          do: %{message: existing, duplicate?: true},
          else: Repo.rollback(:identity_conflict)
    end
  end

  # Browsers paste LF line endings while .eml exports commonly use CRLF.
  # Retain the first original bytes and compare equivalent transport line endings.
  defp same_source?(existing, raw) do
    with "historical_import" <- existing.source["kind"],
         {:ok, original} <- Base.decode64(existing.source["original_eml"] || "") do
      String.replace(original, "\r\n", "\n") == String.replace(raw, "\r\n", "\n")
    else
      _ -> false
    end
  end

  defp insert!(scope, preview, raw, context) do
    message = preview.message
    participants = participants(message)

    conversation =
      case Conversations.find_thread(Repo, preview.mailbox.id, participants, [
             message.in_reply_to | message.references
           ]) do
        {:ok, conversation} ->
          conversation

        {:error, reason} when reason in [:not_found, :ambiguous] ->
          case Conversations.create(Repo, %{
                 mailbox_ref: preview.mailbox.id,
                 participants: participants,
                 subject: message.envelope["subject"],
                 actor_id: scope.user.id
               }) do
            {:ok, conversation} -> conversation
            {:error, reason} -> Repo.rollback(reason)
          end
      end

    attrs =
      Map.take(message, [
        :envelope,
        :rfc_message_id,
        :in_reply_to,
        :references,
        :occurred_at,
        :body_text,
        :body_html
      ])

    attrs = Map.put(attrs, :body_text, message.body_text || message.body_html)

    attrs =
      Map.merge(attrs, %{
        direction: :inbound,
        outcome: :received,
        actor_id: scope.user.id,
        source: %{
          "kind" => "historical_import",
          "sha256" => message.fingerprint,
          "context" => context,
          "original_eml" => Base.encode64(raw)
        }
      })

    case Conversations.insert_message(Repo, conversation.id, attrs) do
      {:ok, saved} -> %{message: saved, duplicate?: false}
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  def contact_history(scope, addresses) do
    with true <- Volunteers.superadmin?(scope), {:ok, boxes} <- Mailboxes.all(scope) do
      refs = Enum.map(boxes, & &1.id)
      emails = Enum.map(addresses, & &1.email)

      Repo.all(
        from c in Conversation,
          where:
            c.mailbox_ref in ^refs and fragment("? && ?::varchar[]", c.participants, ^emails),
          order_by: [desc: c.updated_at],
          limit: 100
      )
    else
      _ -> []
    end
  end

  defp find_existing(ref, id),
    do:
      Repo.one(
        from m in Message, where: m.mailbox_ref == ^ref and m.rfc_message_id == ^id, limit: 1
      )

  defp participants(message),
    do:
      Conversation.normalize_participants([
        message.envelope["from"]
        | message.envelope["to"] ++ message.envelope["cc"] ++ message.envelope["bcc"]
      ])

  defp validate_source(raw) when is_binary(raw) and byte_size(raw) > 0 do
    if byte_size(raw) <= source_limit(), do: :ok, else: {:error, :too_large}
  end

  defp validate_source(_), do: {:error, :invalid_message}

  defp match_contacts(emails) do
    matches =
      Repo.all(
        from address in Address,
          join: person in Person,
          on: person.id == address.person_id,
          join: canonical in Person,
          on: canonical.id == coalesce(person.canonical_id, person.id),
          where: address.email in ^emails,
          select: {address.email, %{person_id: canonical.id, name: canonical.name}}
      )
      |> Map.new()

    Enum.map(emails, fn email ->
      matches
      |> Map.get(email, %{person_id: nil, name: nil})
      |> Map.put(:email, email)
    end)
  end

  defp match_fingerprint(rows),
    do:
      rows
      |> Enum.map(&{&1.email, &1.person_id})
      |> :erlang.term_to_binary()
      |> HistoricalEmail.fingerprint()
end
