defmodule PauseAiCa.Assistant.GroupAccess do
  @moduledoc """
  One account, with the same directory permission as Manage > Accounts.
  Keep the search and the result on the server. Only the generic action is reviewed
  and retained. The provider cannot supply, change or replay a search target.
  """
  use Gettext, backend: PauseAiCaWeb.Gettext
  import Ecto.Query
  alias PauseAiCa.{Assistant, Repo, Volunteers}
  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Incubators.Membership
  alias PauseAiCa.Accounts.AccessGrant
  alias PauseAiCa.Volunteers.{Group, Manager}

  @question "Check group access for the selected account. The website verifies permission and displays the result locally. No account details are shared."
  @patterns [
    ~r/^does (.+?) have access(?: now)?(?:\?? (?:to|in) (.+?))?\??$/iu,
    ~r/^(?:is|est-ce que) (.+?) (?:a (?:group )?(?:member|manager) (?:of|in|for)|a acc[eè]s (?:[aà]|au)) (.+?)\??$/iu,
    ~r/^(.+?) a-t-(?:il|elle) acc[eè]s (?:[aà]|au) (.+?)\s*\?$/iu,
    ~r/^(?:what (?:group )?access does (.+?) have|quels sont les acc[eè]s de (.+?))\s*\?$/iu
  ]

  def parse(text) when is_binary(text) and byte_size(text) <= 512 do
    text = String.replace(String.trim(text), ~r/\s+/u, " ")

    Enum.find_value(@patterns, fn pattern ->
      case Regex.run(pattern, text, capture: :all_but_first) do
        [who] -> query(who, nil)
        ["", who] -> query(who, nil)
        [who, groups] -> query(who, groups)
        _ -> nil
      end
    end)
  end

  def parse(_), do: nil

  defp query(who, groups) do
    who = String.trim(who)

    labels =
      if groups,
        do: String.split(groups, ~r/\s*(?:,|\/|&)\s*|\s+(?:and\/or|et\/ou|and|or|et|ou)\s+/iu),
        else: []

    if byte_size(who) in 2..254 and
         (Regex.match?(~r/^[\p{L}\p{M} .’'-]+$/u, who) or
            Regex.match?(~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/u, who)) and
         length(labels) <= 6 and
         Enum.all?(labels, &Regex.match?(~r/^[\p{L}\p{M}\p{N} ’'-]{1,64}$/u, &1)) do
      {who, Enum.map(labels, &label/1)}
    end
  end

  defp label(text),
    do: text |> Assistant.QueueLookup.normalize() |> String.replace_prefix("pauseai ", "")

  def prepare(%{"text" => text} = request, messages, false) do
    case parse(text) do
      nil ->
        {request, messages, nil}

      query ->
        context = Map.take(request["context"], ~w(locale app_version build))

        request = %{
          request
          | "text" => @question,
            "context" => Map.merge(context, %{"access_check" => true, "history" => []})
        }

        {request, [], query}
    end
  end

  def prepare(request, messages, _), do: {request, messages, nil}

  def offer(%{"text" => @question, "context" => %{"access_check" => true, "locale" => locale}}) do
    %{
      name: "group_access",
      description:
        "Check one account’s group roles locally. The website checks directory permissions. No names, identifiers or results are available to the model.",
      required: true,
      receipt:
        Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
          gettext("Ask again to check current group access.")
        end)
    }
  end

  def offer(_), do: nil

  def released({:ok, %{lookup: "group_access"} = reply}, scope, request, config, {who, labels}) do
    with %{name: "group_access"} <- offer(request),
         :ok <- Assistant.authorize(scope, :response, config),
         :ok <- audit(scope, config, "requested") do
      result = if Volunteers.superadmin?(scope), do: lookup(who, labels), else: :forbidden
      status = if is_map(result), do: "available", else: Atom.to_string(result)

      with :ok <- audit(scope, config, status) do
        {:ok, Map.put(reply, :queue, {:group_access, result})}
      else
        _ -> {:error, :unavailable}
      end
    else
      _ -> {:error, :unavailable}
    end
  end

  def released({:ok, _}, _, _, _, _), do: {:error, :unavailable}
  def released(error, _, _, _, _), do: error

  defp audit(scope, config, status) do
    Assistant.record(
      scope,
      %{"kind" => "onboarding_lookup", "tool" => "group_access", "status" => status},
      config
    )
  end

  defp lookup(who, labels) do
    selector =
      if String.contains?(who, "@"),
        do: dynamic([u], u.email == ^String.downcase(who)),
        else: dynamic([u], fragment("lower(trim(?)) = lower(?)", u.name, ^who))

    candidates =
      from u in User,
        where: not is_nil(u.confirmed_at),
        select: %{id: u.id, admin: u.superadmin},
        limit: 2

    case Repo.all(where(candidates, ^selector)) do
      [user] -> roles(user, labels)
      [] -> :missing
      _ -> :ambiguous
    end
  end

  defp roles(user, labels) do
    rows =
      Repo.all(
        from g in Group,
          left_join: m in Manager,
          on: m.group_id == g.id and m.user_id == ^user.id,
          left_join: i in Membership,
          on:
            i.group_id == g.id and i.user_id == ^user.id and
              i.status in ["approved", "admitted"] and not i.external_removal_pending,
          order_by: g.name,
          distinct: true,
          select: {g.name, not is_nil(m.id), not is_nil(i.id)}
      )

    rows =
      if labels == [],
        do: rows,
        else: Enum.filter(rows, fn {name, _, _} -> label(name) in labels end)

    if rows == [] or (labels != [] and length(rows) != length(Enum.uniq(labels))) do
      :unknown_group
    else
      %{
        rows: rows,
        admin: user.admin,
        nationwide: AccessGrant.granted?(user.id, :volunteer_follow_up, :organization),
        id: user.id
      }
    end
  end

  def present(result, receipt, scope, locale) do
    if Volunteers.superadmin?(scope) do
      %{role: "assistant", text: answer(result, locale), directory_result: true, receipt: receipt}
    else
      %{
        role: "assistant",
        text: gettext("Only a website superadmin can check another account’s access.")
      }
    end
  end

  defp answer(:ambiguous, _),
    do: gettext("More than one account matches. Ask again with the confirmed email address.")

  defp answer(:missing, _),
    do: gettext("I couldn’t match a confirmed account. Ask again with the exact email address.")

  defp answer(:unknown_group, _),
    do: gettext("I couldn’t match the group names. Use the names shown in Manage → Groups.")

  defp answer(:forbidden, _),
    do: gettext("Only a website superadmin can check another account’s access.")

  defp answer(result, locale) do
    rows =
      Enum.map_join(result.rows, "\n\n", fn {group, manager, member} ->
        name = String.replace(group, ~r/[^\p{L}\p{M}\p{N} ’'-]/u, "")
        name <> " — " <> role(manager, member)
      end)

    access =
      cond do
        result.admin ->
          gettext("Website superadmin with access to all groups and nationwide onboarding.")

        result.nationwide ->
          gettext("Nationwide onboarding enabled. This covers open requests across Canada.")

        true ->
          gettext("Nationwide onboarding disabled.")
      end

    rows <>
      "\n\n" <>
      access <>
      "\n\n[" <> gettext("View account") <> "](/manage/accounts/#{result.id}?locale=#{locale})"
  end

  defp role(true, true), do: gettext("manager and member")
  defp role(true, false), do: gettext("manager only")
  defp role(false, true), do: gettext("member only")
  defp role(false, false), do: gettext("no group role")
end
