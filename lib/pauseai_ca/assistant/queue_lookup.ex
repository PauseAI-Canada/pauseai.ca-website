defmodule PauseAiCa.Assistant.QueueLookup do
  @moduledoc """
  A released selection can only run the read offered
  for this question. Scope, filters, counts and destinations come from the host.
  """
  use Gettext, backend: PauseAiCaWeb.Gettext
  @behaviour PhoenixAgentAssistant.ReadLookup
  alias PauseAiCa.{Assistant, Participation, Volunteers, Incubators, Repo}
  import Ecto.Query

  @tools %{
    "onboarding_counts" => "open volunteer requests and how many still need an organizer",
    "poster_requests" => "open requests where volunteers chose to put up posters",
    "task_counts" => "unfinished group tasks and how many have no assignee",
    "poster_tasks" => "unfinished tasks with poster or affich in the title",
    "membership_counts" => "active group members",
    "group_signup" => "the public volunteer signup link for a group",
    "welcome_calls" => "upcoming scheduled welcome calls"
  }

  @impl true
  def offer(%{"context" => %{"access_check" => true}} = request),
    do: Assistant.GroupAccess.offer(request)

  def offer(%{"text" => text, "context" => %{"locale" => locale} = context})
      when locale in ["en", "fr"] do
    with false <- !!context["guided_mode"],
         name when is_binary(name) <- intent(normalize(text)) do
      %{
        name: name,
        description:
          "Select for " <>
            Map.fetch!(@tools, name) <>
            ". The site checks access and shows the result. Never guess counts or names.",
        receipt:
          Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
            gettext("Ask again for an up-to-date result.")
          end)
      }
    else
      _ -> nil
    end
  end

  def offer(_), do: nil

  defp intent(question) do
    posters = Regex.match?(~r/\b(posters?|postering|affiches?|afficher|affichage)\b/, question)
    tasks = Regex.match?(~r/\b(tasks?|board|taches?|tableau)\b/, question)

    cond do
      Regex.match?(~r/\b(link|url|lien|where|ou)\b/, question) and
          Regex.match?(~r/\b(sign ?up|join|register|inscription|inscrire|rejoindre)\b/, question) ->
        "group_signup"

      not Regex.match?(
        ~r/\b(how many|count|number|who|combien|nombre|qui|any|reste|how big|show|list|which|quelles?|quels?|affiche moi|y a t il)\b/,
        question
      ) ->
        nil

      tasks ->
        if posters, do: "poster_tasks", else: "task_counts"

      posters ->
        "poster_requests"

      Regex.match?(~r/\b(calls?|appels?)\b/, question) ->
        "welcome_calls"

      Regex.match?(~r/\b(members?|membres?)\b/, question) ->
        "membership_counts"

      Regex.match?(
        ~r/\b(requests?|queue|follow up|followup|onboarding|unclaimed|waiting|awaiting|unassigned|demandes?|suivi|accueil|attente|relancer|prises? en charge|attendent|sans responsable)\b/,
        question
      ) ->
        "onboarding_counts"

      true ->
        nil
    end
  end

  def released(
        {:ok, %{analysis: values, lookup: "group_summary", analysis_ref: id} = reply},
        scope,
        request,
        config
      ) do
    with :ok <- Assistant.authorize(scope, :response, config),
         ^id <- group_id(scope, request["text"]),
         names when length(names) >= 2 <- PauseAiCa.Assistant.GroupSummary.sources(scope, request),
         true <- Enum.all?(names, &enabled?/1) do
      {:ok, Map.put(reply, :queue, %{group_id: id, data: {names, values}})}
    else
      _ -> {:error, :unavailable}
    end
  end

  def released({:ok, %{lookup: name} = reply}, scope, request, config) do
    with %{name: ^name} <- offer(request),
         :ok <- Assistant.authorize(scope, :response, config),
         :ok <- audit(scope, config, name, "requested") do
      result = read(scope, request["text"], name)

      case audit(
             scope,
             config,
             name,
             if(is_map(result), do: "available", else: Atom.to_string(result))
           ) do
        :ok -> {:ok, Map.put(reply, :queue, result)}
        _ -> {:error, :unavailable}
      end
    else
      _ -> {:error, :unavailable}
    end
  end

  def released(result, _, _, _), do: result

  defp audit(scope, config, name, status) do
    Assistant.record(
      scope,
      %{"kind" => "onboarding_lookup", "tool" => name, "status" => status},
      config
    )
  end

  @doc false
  def group_id(scope, text) do
    question = " " <> normalize(text) <> " "

    matches =
      Enum.filter(Volunteers.groups(scope), fn group ->
        label = normalize(group.name) |> String.replace_prefix("pauseai ", "")
        label != "" and String.contains?(question, " " <> label <> " ")
      end)

    case matches do
      [group] -> group.id
      _ -> nil
    end
  end

  @doc false
  def read(scope, text, name) do
    with id when is_binary(id) <- group_id(scope, text),
         true <- enabled?(name),
         result when is_map(result) <- fetch(name, scope, id) do
      %{group_id: id, data: result}
    else
      _ -> :unavailable
    end
  rescue
    _ -> :failed
  end

  defp enabled?(key) when key in ["task_counts", "poster_tasks"],
    do: Application.get_env(:pauseai_ca, :tasks_enabled, false)

  defp enabled?("welcome_calls"),
    do: Application.get_env(:pauseai_ca, :welcome_calls_enabled, false)

  defp enabled?(_), do: Application.get_env(:pauseai_ca, :incubators_enabled, false)

  defp fetch("onboarding_counts", scope, id), do: Participation.queue_counts(scope, id)
  defp fetch("poster_requests", scope, id), do: Participation.poster_counts(scope, id)

  defp fetch("group_signup", _, id) do
    %{published: match?({:ok, _}, Incubators.public_group(id))}
  end

  defp fetch("welcome_calls", _, id) do
    now = DateTime.utc_now()

    query =
      from s in PauseAiCa.Welcome.Session,
        where: s.group_id == ^id and s.status == "scheduled" and s.starts_at > ^now

    %{total: Repo.aggregate(query, :count)}
  end

  defp fetch("membership_counts", _, id) do
    query =
      from m in PauseAiCa.Incubators.Membership,
        where:
          m.group_id == ^id and m.status in ["approved", "admitted"] and
            not m.external_removal_pending

    %{total: Repo.aggregate(query, :count)}
  end

  defp fetch(name, _, id) when name in ["task_counts", "poster_tasks"] do
    query =
      from t in PauseAiCa.Tasks.Task,
        where: t.group_id == ^id and t.status in ["open", "in_progress", "in_review"]

    query =
      if name == "poster_tasks",
        do: where(query, [t], ilike(t.title, "%poster%") or ilike(t.title, "%affich%")),
        else: query

    Repo.one!(
      from t in query, select: %{total: count(), waiting: filter(count(), is_nil(t.assignee_id))}
    )
  end

  @doc false
  def normalize(text) do
    text
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}/u, "")
    |> String.replace(~r/[^\p{L}\p{N}]+/u, " ")
    |> String.trim()
  end

  def present(reply, scope, locale) do
    Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
      render_result(reply, scope, locale)
    end)
  end

  defp render_result(%{queue: {:group_access, result}, text: receipt}, scope, locale),
    do: Assistant.GroupAccess.present(result, receipt, scope, locale)

  defp render_result(
         %{queue: %{group_id: id, data: data}, lookup: name, text: receipt},
         scope,
         locale
       ) do
    case Enum.find(Volunteers.groups(scope), &(&1.id == id)) do
      nil ->
        unavailable()

      group ->
        label = String.replace(group.name, ~r/[^\p{L}\p{M}\p{N} ’'-]/u, "")
        body = answer(name, data, id, locale)
        %{role: "assistant", text: "**#{label}**\n\n#{body}", queue_group: id, receipt: receipt}
    end
  end

  defp render_result(%{queue: :failed}, _, _),
    do: %{
      role: "assistant",
      text: gettext("I couldn’t check the queue. Please try again.")
    }

  defp render_result(%{queue: :unavailable}, _, _), do: unavailable()

  defp answer("group_summary", {names, values}, id, locale) do
    Enum.map_join(names, "\n\n", fn name ->
      data = %{total: Map.fetch!(values, name <> "_total"), waiting: values[name <> "_waiting"]}
      answer(name, data, id, locale)
    end)
  end

  defp answer("onboarding_counts", %{total: 0}, _, _),
    do: gettext("There are no open volunteer requests.")

  defp answer("onboarding_counts", %{waiting: 0}, id, locale) do
    gettext("Every open request already has an organizer.") <>
      "\n\n" <>
      link(
        gettext("View open requests"),
        "/manage/local-interest?locale=#{locale}&group=#{id}&followup=open"
      )
  end

  defp answer("onboarding_counts", %{waiting: n, total: total}, id, locale) do
    text =
      cond do
        total == 1 ->
          gettext("One volunteer is waiting for an organizer to follow up.")

        n == 1 ->
          gettext("1 of %{total} open volunteer requests still needs an organizer.", total: total)

        true ->
          gettext("%{n} of %{total} open volunteer requests still need an organizer.",
            n: n,
            total: total
          )
      end

    text <>
      "\n\n" <>
      follow_up() <>
      "\n\n" <>
      link(
        gettext("View unclaimed requests"),
        "/manage/local-interest?locale=#{locale}&group=#{id}&followup=unclaimed"
      )
  end

  defp answer("poster_requests", %{total: 0}, _, _),
    do:
      gettext(
        "No open requests mention putting up posters. Ask for the group signup link to recruit helpers."
      )

  defp answer("poster_requests", %{total: n, waiting: waiting}, id, locale) do
    summary =
      if n == 1 do
        gettext("One volunteer offered to put up posters.")
      else
        gettext("%{n} volunteers offered to put up posters.", n: n)
      end

    next =
      cond do
        waiting == 0 ->
          gettext("Check with the organizers already following up.")

        waiting == n ->
          follow_up()

        true ->
          gettext("Requests without an organizer: %{waiting}.", waiting: waiting) <>
            " " <> follow_up()
      end

    summary <>
      "\n\n" <>
      next <>
      "\n\n" <>
      link(
        gettext("View poster requests"),
        "/manage/local-interest?locale=#{locale}&group=#{id}&followup=posters"
      )
  end

  defp answer(name, %{total: n, waiting: waiting}, id, locale)
       when name in ["task_counts", "poster_tasks"] do
    summary =
      if name == "poster_tasks",
        do:
          gettext("Unfinished poster tasks: %{n}. Unassigned: %{waiting}.",
            n: n,
            waiting: waiting
          ),
        else: gettext("Unfinished tasks: %{n}. Unassigned: %{waiting}.", n: n, waiting: waiting)

    advice =
      if waiting > 0,
        do: gettext("Check who can help, then choose them under Assigned to and save."),
        else: gettext("Choose Add task to give a volunteer a new assignment.")

    summary <>
      "\n\n" <>
      advice <>
      "\n\n" <>
      link(gettext("Open the group task board"), "/manage/tasks?locale=#{locale}&group=#{id}")
  end

  defp answer("membership_counts", %{total: n}, id, locale) do
    gettext("Active members: %{n}. This excludes pending requests.", n: n) <>
      "\n\n" <>
      link(
        gettext("Review requests and members"),
        "/manage/groups?locale=#{locale}&group=#{id}&tab=members"
      )
  end

  defp answer("welcome_calls", %{total: n}, id, locale) do
    gettext("Upcoming welcome calls: %{n}.", n: n) <>
      "\n\n" <>
      link(gettext("Manage welcome calls"), "/manage/welcome-calls?locale=#{locale}&group=#{id}")
  end

  defp answer("group_signup", %{published: false}, _, _),
    do: gettext("This group has no public signup page.")

  defp answer("group_signup", _, id, locale) do
    path = if locale == "fr", do: "/fr/groupes", else: "/en/groups"

    gettext(
      "Share this link. Choose Get involved on the group card, then confirm your email after signing up."
    ) <> "\n\n" <> link(gettext("Volunteer with this group"), "#{path}#group-#{id}")
  end

  defp follow_up,
    do: gettext("Open a request and choose “I’ll follow up” before contacting the volunteer.")

  defp link(label, path), do: "[#{label}](#{path})"

  defp unavailable do
    %{
      role: "assistant",
      text: gettext("Please name one group you manage. I can only check your groups.")
    }
  end

  def refresh(messages, scope) do
    messages =
      if Enum.any?(messages, &Map.has_key?(&1, :directory_result)) and
           not Volunteers.superadmin?(scope) do
        Enum.map(messages, fn
          %{directory_result: true, receipt: receipt} -> %{role: "assistant", text: receipt}
          message -> message
        end)
      else
        messages
      end

    if Enum.any?(messages, &Map.has_key?(&1, :queue_group)) do
      allowed = MapSet.new(Volunteers.groups(scope), & &1.id)

      Enum.map(messages, fn
        %{queue_group: id, receipt: receipt} = message ->
          if MapSet.member?(allowed, id), do: message, else: %{role: "assistant", text: receipt}

        message ->
          message
      end)
    else
      messages
    end
  end
end
