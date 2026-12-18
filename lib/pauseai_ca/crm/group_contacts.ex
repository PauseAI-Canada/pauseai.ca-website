defmodule PauseAiCa.CRM.GroupContacts do
  @moduledoc """
  A projection of the selected group's relationships. A CRM match can restrict
  an address but never grants access to an identity, another address or notes.
  """
  import Ecto.Query
  alias PauseAiCa.{Mail, Participation, Repo, Volunteers}
  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Incubators.Membership
  alias PauseAiCa.CRM.GroupNote
  alias PauseAiCa.Volunteers.Group
  alias PhoenixCRM.{Person, Address}

  @size 25
  def page(scope, group, term, page) when is_binary(term) and is_integer(page) do
    with :ok <- authorize(scope, group) do
      term = term |> String.trim() |> String.slice(0, 120)

      rows =
        from c in subquery(contacts(scope, group)),
          where: fragment("strpos(lower(?),lower(?)) > 0", c.name, ^term)

      total = Repo.aggregate(rows, :count)
      pages = max(1, Integer.ceil_div(total, @size))
      page = min(max(page, 1), pages)

      entries =
        Repo.all(
          from c in rows,
            order_by: [asc: c.name, asc: c.id],
            limit: @size,
            offset: ^((page - 1) * @size)
        )

      {:ok,
       %{
         entries: enrich(scope, group, entries),
         page: page,
         pages: pages,
         total: total,
         term: term
       }}
    end
  end

  defp authorize(scope, group) do
    if is_binary(group) && Enum.any?(Volunteers.groups(scope), &(&1.id == group)),
      do: :ok,
      else: {:error, :unauthorized}
  end

  defp contacts(scope, group) do
    # Only project fields belonging to the local relationship. In particular,
    # never substitute a CRM name or preferred address from a different source.
    members =
      from m in Membership,
        join: u in User,
        on: u.id == m.user_id,
        where:
          m.group_id == ^group and m.status in ["approved", "admitted"] and
            not m.external_removal_pending and not is_nil(u.confirmed_at),
        select: %{
          id: m.id,
          user_id: u.id,
          name: m.display_name,
          email: type(fragment("lower(?)", u.email), :string)
        }

    requests =
      from r in Participation.open_group_requests(scope, group),
        distinct: fragment("lower(?)", r.email),
        order_by: [desc: r.confirmed_at, desc: r.id],
        select: %{
          id: r.id,
          email: type(fragment("lower(?)", r.email), :string),
          name: r.name,
          locale: r.locale,
          user_id: r.user_id,
          owner: r.followup_owner_id
        }

    local =
      from r in subquery(requests),
        full_join: m in subquery(members),
        on: m.email == r.email and (is_nil(r.user_id) or r.user_id == m.user_id),
        select: %{
          id: coalesce(r.id, m.id),
          request_id: r.id,
          membership_id: m.id,
          name: coalesce(m.name, coalesce(r.name, "")),
          email: coalesce(r.email, m.email),
          locale: r.locale,
          owner: r.owner
        }

    from c in subquery(local),
      left_join: a in Address,
      on: a.email == c.email,
      left_join: p in Person,
      on: p.id == a.person_id,
      left_join: canonical in Person,
      on: canonical.id == p.canonical_id,
      where: is_nil(p.archived_at) and is_nil(canonical.archived_at),
      select: c
  end

  defp enrich(_, _, []), do: []

  defp enrich(scope, group, entries) do
    blocked = Mail.suppressed_emails(Enum.map(entries, & &1.email))

    owners =
      Participation.group_owners(
        scope,
        group,
        Enum.map(entries, & &1.request_id) |> Enum.reject(&is_nil/1)
      )

    ids = Enum.flat_map(entries, &[&1.request_id, &1.membership_id]) |> Enum.reject(&is_nil/1)

    notes =
      Repo.all(
        from n in GroupNote,
          left_join: u in User,
          on: u.id == n.author_id,
          where: n.group_id == ^group and (n.request_id in ^ids or n.membership_id in ^ids),
          order_by: [desc: n.inserted_at],
          select: %{
            id: n.id,
            subject: coalesce(n.request_id, n.membership_id),
            body: n.body,
            author: u.name,
            at: n.inserted_at
          }
      )
      |> Enum.group_by(& &1.subject)

    for c <- entries do
      owner = owners[c.request_id]

      contact? =
        (is_nil(c.request_id) || (owner != nil && c.owner == scope.user.id)) &&
          !MapSet.member?(blocked, c.email)

      history =
        (Map.get(notes, c.request_id, []) ++ Map.get(notes, c.membership_id, []))
        |> Enum.sort_by(& &1.at, {:desc, DateTime})

      %{c | email: if(contact?, do: c.email)} |> Map.merge(%{notes: history, owner_name: owner})
    end
  end

  def add_note(scope, group, id, text) when is_binary(text) do
    body = String.trim(text)

    with :ok <- authorize(scope, group),
         {:ok, id} <- Ecto.UUID.cast(id),
         true <- body != "" and byte_size(body) <= 8000 and String.length(body) <= 2000 do
      Repo.transaction(fn ->
        Repo.one(from g in Group, where: g.id == ^group, lock: "FOR UPDATE") ||
          Repo.rollback(:unauthorized)

        if authorize(scope, group) != :ok, do: Repo.rollback(:unauthorized)

        c =
          Repo.one(from c in subquery(contacts(scope, group)), where: c.id == ^id) ||
            Repo.rollback(:unauthorized)

        if c.request_id do
          Repo.one(
            from r in Participation.open_group_requests(scope, group),
              where: r.id == ^id,
              lock: "FOR UPDATE"
          ) || Repo.rollback(:unauthorized)
        end

        # Prefer the durable membership only when it is itself the selected relationship.
        Repo.insert!(%GroupNote{
          group_id: group,
          author_id: scope.user.id,
          body: body,
          request_id: c.request_id,
          membership_id: if(is_nil(c.request_id), do: c.membership_id)
        })
      end)
    else
      false -> {:error, :invalid_note}
      _ -> {:error, :unauthorized}
    end
  end

  def add_note(_, _, _, _), do: {:error, :invalid_note}
end
