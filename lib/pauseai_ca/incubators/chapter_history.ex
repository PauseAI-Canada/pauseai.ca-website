defmodule PauseAiCa.Incubators.ChapterHistory do
  @moduledoc "Group-scoped editorial revision metadata and on-demand snapshot comparison."
  import Ecto.Query
  alias PauseAiCa.{Incubators, Repo}
  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Incubators.{ChapterEdit, ChapterPage, ChapterPageEdit, Profile}

  def load(scope, group_id, slug, before, pair) do
    with {:ok, %Profile{published: true} = profile} <- Incubators.configuration(scope, group_id),
         {:ok, title, edits} <- document(profile, slug) do
      {latest, published} =
        Repo.one(
          from e in edits,
            select: {max(e.revision), filter(max(e.revision), e.action == "published")}
        )

      upper = before || (latest || 0) + 1

      rows =
        Repo.all(
          from e in edits,
            left_join: u in User,
            on: u.id == e.actor_id,
            where: e.revision < ^upper,
            order_by: [desc: e.revision],
            limit: 21,
            select: %{
              version: e.revision,
              action: e.action,
              at: e.inserted_at,
              author: fragment("COALESCE(NULLIF(?, ''), ?)", u.name, u.email)
            }
        )

      versions =
        Enum.map(
          Enum.take(rows, 20),
          &Map.merge(&1, %{current: &1.version == latest, published: &1.version == published})
        )

      {:ok,
       %{
         title: title,
         versions: versions,
         more?: length(rows) > 20,
         comparison: comparison(edits, pair)
       }}
    else
      _ -> {:error, :forbidden}
    end
  end

  defp document(profile, nil) do
    {:ok, %{"en" => profile.name_en, "fr" => profile.name_fr},
     from(e in ChapterEdit, where: e.group_id == ^profile.group_id)}
  end

  defp document(%Profile{chapter_content: content} = profile, slug) when is_map(content) do
    case Repo.get_by(ChapterPage, group_id: profile.group_id, slug: slug) do
      nil ->
        :error

      page ->
        {:ok, %{"en" => page.draft["title"], "fr" => page.draft["title"]},
         from(e in ChapterPageEdit, where: e.page_id == ^page.id)}
    end
  end

  defp document(_, _), do: :error

  defp comparison(edits, {a, b}) when is_integer(a) and is_integer(b) do
    sources =
      Repo.all(from e in edits, where: e.revision in ^[a, b], select: {e.revision, e.content})
      |> Map.new()

    with {:ok, first} <- Map.fetch(sources, a), {:ok, last} <- Map.fetch(sources, b) do
      {a, b, first, last}
    else
      _ -> nil
    end
  end

  defp comparison(_, _), do: nil
end
