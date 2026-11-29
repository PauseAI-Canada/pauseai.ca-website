defmodule PauseAiCa.Volunteers.ManagerNotifications do
  @moduledoc "Transactional account notices for changes to group manager assignments."
  use Ecto.Schema
  import Ecto.Query
  import Swoosh.Email, except: [from: 2]
  require Logger

  alias PauseAiCa.{Mailer, Repo}
  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Volunteers.Manager
  alias PauseAiCaWeb.Emails.Layout

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "manager_notifications" do
    field :assignment_id, :binary_id
    field :user_id, :binary_id
    field :actor_id, :binary_id
    field :group_id, :binary_id
    field :group_name, :string
    field :action, :string
    field :status, :string, default: "queued"
    field :outcome, :string
    timestamps(type: :utc_datetime_usec)
  end

  # Call inside the same transaction as the assignment change.
  def grant!(group, user_id, actor_id) do
    now = DateTime.utc_now(:second)

    attrs = %{
      id: Ecto.UUID.generate(),
      group_id: group.id,
      user_id: user_id,
      inserted_at: now,
      updated_at: now
    }

    case Repo.insert_all(Manager, [attrs],
           conflict_target: [:group_id, :user_id],
           on_conflict: :nothing,
           returning: true
         ) do
      {1, [assignment]} ->
        enqueue!(assignment, group, actor_id, "granted")
        assignment

      {0, []} ->
        Repo.get_by!(Manager, group_id: group.id, user_id: user_id)
    end
  end

  def remove!(query, group, actor_id) do
    {_count, deleted} = Repo.delete_all(from m in query, select: m)

    Enum.each(deleted, &enqueue!(&1, group, actor_id, "removed"))
    :ok
  end

  defp enqueue!(assignment, group, actor_id, action) do
    Repo.insert!(%__MODULE__{
      assignment_id: assignment.id,
      user_id: assignment.user_id,
      actor_id: actor_id,
      group_name: group.name,
      group_id: group.id,
      action: action
    })
  end

  def dispatch_pending(deliver \\ &Mailer.deliver_account_access/2) do
    now = DateTime.utc_now()

    Repo.update_all(
      from(n in __MODULE__, where: n.status == "sending" and n.updated_at < ago(15, "minute")),
      set: [status: "unknown", outcome: "interrupted_dispatch", updated_at: now]
    )

    Repo.all(
      from n in __MODULE__,
        where: n.status == "queued",
        order_by: [asc: n.inserted_at, asc: n.id],
        limit: 100
    )
    |> Enum.each(&dispatch(&1, deliver))
  end

  defp dispatch(notice, deliver) do
    query = from n in __MODULE__, where: n.id == ^notice.id

    {claimed, _} =
      Repo.update_all(from(n in query, where: n.status == "queued"),
        set: [status: "sending", updated_at: DateTime.utc_now()]
      )

    if claimed == 1 do
      started = System.monotonic_time(:millisecond)
      {status, outcome} = delivery_outcome(notice, deliver)

      Repo.update_all(from(n in query, where: n.status == "sending"),
        set: [status: status, outcome: outcome, updated_at: DateTime.utc_now()]
      )

      elapsed = System.monotonic_time(:millisecond) - started

      Logger.info(
        "manager_notice id=#{notice.id} status=#{status} outcome=#{outcome} elapsed_ms=#{elapsed}"
      )
    end
  end

  defp delivery_outcome(notice, deliver) do
    case Repo.get(User, notice.user_id) do
      %User{email: address, confirmed_at: confirmed} when not is_nil(confirmed) ->
        Logger.info("manager_notice id=#{notice.id} account_mail attempt")
        notice |> email(address) |> deliver.(admin_actor_id: notice.actor_id) |> classify()

      _ ->
        {"suppressed", "recipient_unavailable"}
    end
  rescue
    _ -> {"unknown", "exception"}
  catch
    _, _ -> {"unknown", "interrupted_dispatch"}
  end

  defp classify({:ok, _}), do: {"accepted", "provider_accepted"}

  defp classify({:error, reason})
       when reason in [
              :staging_admin_required,
              :mail_environment_blocked,
              :recipient_delivery_hold
            ],
       do: {"suppressed", Atom.to_string(reason)}

  defp classify({:error, {status, _}}) when status in 400..499 and status != 408,
    do: {"failed", "provider_rejected"}

  defp classify({:error, reason}) when reason in [:smtp_rejected, :rejected],
    do: {"failed", "provider_rejected"}

  defp classify(_), do: {"unknown", "provider_outcome_unconfirmed"}

  defp email(notice, address) do
    {title_en, title_fr, body_en, body_fr} = content(notice.action, notice.group_name)

    {html, text} =
      Layout.account(title_en, title_fr, [{body_en, body_fr}], nil,
        footer:
          {"You received this message because your group manager access changed. If you have questions, contact canada@pauseai.ca.",
           "Vous recevez ce message parce que vos droits de gestion de groupe ont changé. Pour toute question, écrivez à canada@pauseai.ca."}
      )

    new()
    |> to(address)
    |> Swoosh.Email.from(
      Application.get_env(:pauseai_ca, :campaign_sender, {"PauseAI Canada", "info@pauseai.ca"})
    )
    |> subject("#{title_en} · #{title_fr}")
    |> html_body(html)
    |> text_body(text)
  end

  defp content("granted", group) do
    {"You now manage the #{group} group", "Vous gérez maintenant le groupe #{group}",
     "You now have manager access to #{group} on the PauseAI Canada website. Sign in to manage the group.",
     "Votre compte PauseAI Canada dispose maintenant des droits de gestion pour le groupe #{group}."}
  end

  defp content("removed", group) do
    {"Your #{group} manager access has ended",
     "Fin de vos droits de gestion pour le groupe #{group}",
     "Your PauseAI Canada account no longer has manager access for #{group}.",
     "Votre compte PauseAI Canada ne dispose plus des droits de gestion pour le groupe #{group}."}
  end
end
