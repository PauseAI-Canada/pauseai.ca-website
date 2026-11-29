defmodule PauseAiCa.Editorial do
  import Ecto.Query
  import Ecto.Changeset, only: [change: 2]

  alias PauseAiCa.{PageReview, Repo, Volunteers}
  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Editorial.{Edit, Page}

  defdelegate permitted?(scope), to: Volunteers, as: :superadmin?

  def published(slug, locale) do
    Repo.one(from p in Page, where: p.slug == ^slug and p.locale == ^locale, select: p.published)
  end

  def load(scope, slug, locale) do
    if permitted?(scope) do
      {:ok, Repo.get_by(Page, slug: slug, locale: locale) || %Page{slug: slug, locale: locale}}
    else
      {:error, :forbidden}
    end
  end

  def history(scope, %Page{id: id, revision: revision}, before) when is_integer(id) do
    if permitted?(scope) do
      query =
        from e in Edit,
          left_join: u in User,
          on: u.id == e.actor_id,
          where: e.page_id == ^id and e.revision < ^before,
          order_by: [desc: e.revision],
          limit: 21,
          select: %{
            version: e.revision,
            action: e.action,
            at: e.inserted_at,
            author: fragment("COALESCE(NULLIF(?, ''), ?)", u.name, u.email)
          }

      published =
        Repo.one(
          from e in Edit,
            where: e.page_id == ^id and e.action == "published",
            select: max(e.revision)
        )

      rows = Repo.all(query)

      {rows
       |> Enum.take(20)
       |> Enum.map(
         &Map.merge(&1, %{current: &1.version == revision, published: &1.version == published})
       ), length(rows) > 20}
    else
      {[], false}
    end
  end

  def history(_, _, _), do: {[], false}

  def revision_pair(scope, %Page{id: id}, from, to)
      when is_integer(id) and is_integer(from) and is_integer(to) do
    if permitted?(scope) do
      versions =
        Repo.all(
          from e in Edit,
            where: e.page_id == ^id and e.revision in ^[from, to],
            select: {e.revision, e.content}
        )
        |> Map.new()

      with {:ok, first} <- Map.fetch(versions, from),
           {:ok, last} <- Map.fetch(versions, to),
           do: {:ok, first, last}
    else
      :error
    end
  end

  def revision_pair(_, _, _, _), do: :error

  def save(scope, slug, locale, revision, type, submitted) do
    write(scope, slug, locale, revision, fn page ->
      case PhoenixCMS.ContentType.cast(type, submitted, page.draft) do
        {:ok, values} ->
          reviews =
            Map.new(page.reviews, fn {field, doc} ->
              {field, PageReview.sync(doc, review_id(page, field), values[field])}
            end)

          {change(page, draft: values, reviews: reviews), "saved", values}

        {:error, _, errors} ->
          Repo.rollback({:invalid, errors})
      end
    end)
  end

  def publish(scope, slug, locale, revision) do
    write(scope, slug, locale, revision, fn page ->
      if page.revision == 0, do: Repo.rollback(:not_found)
      {change(page, published: page.draft), "published", page.draft}
    end)
  end

  def review_document(%Page{} = page, field) do
    source = Map.fetch!(page.draft, field)
    PageReview.sync(page.reviews[field], review_id(page, field), source)
  end

  def review_people(%{"annotations" => annotations}) do
    ids =
      Enum.flat_map(annotations, fn annotation ->
        [annotation["author_id"], get_in(annotation, ["decision", "actor_id"])] ++
          Enum.map(annotation["replies"], & &1["author_id"])
      end)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    if ids == [] do
      %{}
    else
      from(u in User, where: u.id in ^ids and u.name != "", select: {u.id, u.name})
      |> Repo.all()
      |> Map.new()
    end
  end

  def review(scope, %Page{} = page, field, type, operation, params) do
    write(scope, page.slug, page.locale, page.revision, fn current ->
      unless Enum.any?(type.properties, &(&1.name == field and &1.type == :text)),
        do: Repo.rollback(:invalid)

      doc = review_document(current, field)

      with {:ok, review} <- PageReview.apply_action(doc, scope.user.id, operation, params),
           {:ok, values} <- reviewed_values(type, current.draft, field, doc, review) do
        reviews = Map.put(current.reviews, field, review)
        {change(current, draft: values, reviews: reviews), "review:#{operation}:#{field}", values}
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp reviewed_values(_type, values, _field, %{"source" => source}, %{"source" => source}),
    do: {:ok, values}

  defp reviewed_values(type, values, field, _old, %{"source" => source}) do
    case PhoenixCMS.ContentType.cast(type, %{field => source}, values) do
      {:ok, %{^field => ^source} = updated} -> {:ok, updated}
      _ -> {:error, :invalid}
    end
  end

  defp review_id(page, field), do: "national:#{page.slug}:#{page.locale}:#{field}"

  defp write(%{user: %{id: actor_id}}, slug, locale, revision, operation)
       when slug in [:home, :about, :strategy, :privacy] and locale in ["en", "fr"] do
    Repo.transaction(fn ->
      unless Repo.one(
               from u in User,
                 where: u.id == ^actor_id and u.superadmin and not is_nil(u.confirmed_at),
                 select: u.id,
                 lock: "FOR SHARE"
             ),
             do: Repo.rollback(:forbidden)

      Repo.insert!(%Page{slug: slug, locale: locale, draft: %{}},
        on_conflict: :nothing,
        conflict_target: [:slug, :locale]
      )

      page =
        Repo.one!(
          from p in Page, where: p.slug == ^slug and p.locale == ^locale, lock: "FOR UPDATE"
        )

      if page.revision != revision, do: Repo.rollback(:stale)

      {changeset, action, content} = operation.(page)
      saved = changeset |> Ecto.Changeset.put_change(:revision, revision + 1) |> Repo.update!()

      Repo.insert!(%Edit{
        page_id: saved.id,
        actor_id: actor_id,
        revision: saved.revision,
        action: action,
        content: content
      })

      saved
    end)
  end

  defp write(_, _, _, _, _), do: {:error, :forbidden}
end
