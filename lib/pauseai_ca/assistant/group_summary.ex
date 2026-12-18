defmodule PauseAiCa.Assistant.GroupSummary do
  @moduledoc """
  Optional composite reads. Install as the provider's read_lookup with an analysis
  engine. A single-topic question still uses the original lookup. Each source is
  authorized independently and the same chapter must match throughout the turn.
  """
  @behaviour PhoenixAgentAssistant.ReadLookup
  @behaviour PhoenixAgentAssistant.ReadAnalysis
  alias PauseAiCa.Assistant.QueueLookup

  @topics [
    {"onboarding_counts", ~r/\b(requests?|queue|onboarding|follow up|demandes?|suivi|accueil)\b/},
    {"poster_requests", ~r/\b(posters?|postering|affiches?|affichage)\b/},
    {"task_counts", ~r/\b(tasks?|board|taches?|tableau)\b/},
    {"membership_counts", ~r/\b(members?|membres?)\b/},
    {"welcome_calls", ~r/\b(calls?|appels?)\b/}
  ]

  @impl true
  def offer(request) do
    original = QueueLookup.offer(request)

    with %{name: name} when name not in ["group_signup", "poster_tasks"] <- original,
         names when length(names) >= 2 <- sources(nil, request) do
      %{
        original
        | name: "group_summary",
          description:
            "Report these group counts: " <>
              Enum.join(names, ", ") <>
              ". Each data[name][1] has total and sometimes waiting. Return every integer using name .. '_total' and name .. '_waiting' when present. Never combine counts across categories."
      }
      |> Map.put(:analysis, true)
    else
      _ -> original
    end
  end

  @impl true
  def sources(_, %{"text" => text}) do
    question = QueueLookup.normalize(text)
    for {name, pattern} <- @topics, Regex.match?(pattern, question), do: name
  end

  @impl true
  def fetch(scope, request, name) do
    with true <- name in sources(scope, request),
         %{group_id: id, data: counts} <- QueueLookup.read(scope, request["text"], name) do
      row = Map.new(counts, fn {k, v} -> {Atom.to_string(k), v} end)
      {:ok, [Map.put(row, "scope", digest(id))]}
    else
      _ -> {:error, :unavailable}
    end
  end

  @impl true
  def validate(scope, request, data, values) do
    with id when is_binary(id) <- QueueLookup.group_id(scope, request["text"]),
         signature = digest(id),
         true <- Enum.all?(data, fn {_, [row]} -> row["scope"] == signature end),
         expected =
           for(
             {name, [row]} <- data,
             {k, v} <- Map.delete(row, "scope"),
             into: %{},
             do: {name <> "_" <> k, v}
           ),
         true <- expected == values do
      {:ok, id}
    else
      _ -> {:error, :unavailable}
    end
  end

  defp digest(id), do: Base.encode16(:crypto.hash(:sha256, id))
end
