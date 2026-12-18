defmodule PauseAiCa.Accounts.AccessGrant do
  @moduledoc """
  Explicit permission on a resource. Only listed pairs can be delegated.
  Group manager assignments and superadmin status have their own authoritative
  records and lifecycle rules. Neither can be written through this ACL.
  """
  use Ecto.Schema
  import Ecto.Query
  alias PauseAiCa.Accounts.{Scope, User}
  alias PauseAiCa.{Repo, Volunteers}

  @delegable [{:volunteer_follow_up, :organization}]
  def delegable, do: @delegable

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "access_grants" do
    field :user_id, :binary_id
    field :permission, :string
    field :resource, :string
    field :granted_by_id, :binary_id
    field :revoked_by_id, :binary_id
    field :revoked_at, :utc_datetime_usec
    timestamps(type: :utc_datetime_usec)
  end

  # The queue owner query and the write lock must use the same scope as reads.
  def active(permission, resource) when {permission, resource} in @delegable do
    from g in __MODULE__,
      where:
        g.permission == ^Atom.to_string(permission) and
          g.resource == ^Atom.to_string(resource) and is_nil(g.revoked_at)
  end

  def for_account(scope, user_id) do
    if Volunteers.superadmin?(scope) do
      entries =
        Repo.all(
          from g in __MODULE__,
            where: g.user_id == ^user_id and is_nil(g.revoked_at),
            select: {g.permission, g.resource}
        )

      Enum.filter(@delegable, fn {p, r} -> {Atom.to_string(p), Atom.to_string(r)} in entries end)
    else
      []
    end
  end

  def granted?(%Scope{user: %User{id: id}}, permission, resource),
    do: granted?(id, permission, resource)

  def granted?(id, permission, resource)
      when is_binary(id) and {permission, resource} in @delegable do
    with {:ok, id} <- Ecto.UUID.cast(id) do
      Repo.exists?(
        from g in active(permission, resource),
          join: u in User,
          on: u.id == g.user_id,
          where: g.user_id == ^id and not is_nil(u.confirmed_at)
      )
    else
      _ -> false
    end
  end

  def granted?(_, _, _), do: false

  def set(scope, user_id, permission, resource, enabled)
      when {permission, resource} in @delegable and is_boolean(enabled) do
    with true <- Volunteers.superadmin?(scope),
         {:ok, id} <- Ecto.UUID.cast(user_id),
         actor = scope.user.id,
         true <- id != actor do
      Repo.transaction(fn ->
        # Lock in stable order so concurrent changes cannot use stale authority.
        users =
          Repo.all(
            from u in User, where: u.id in ^[actor, id], order_by: u.id, lock: "FOR UPDATE"
          )

        user = Enum.find(users, &(&1.id == id))

        unless user && (!enabled || (not is_nil(user.confirmed_at) and !user.superadmin)) &&
                 Volunteers.superadmin?(scope),
               do: Repo.rollback(:unauthorized)

        query = from g in active(permission, resource), where: g.user_id == ^id

        if enabled do
          unless Repo.exists?(query) do
            Repo.insert!(%__MODULE__{
              user_id: id,
              permission: Atom.to_string(permission),
              resource: Atom.to_string(resource),
              granted_by_id: actor
            })
          end
        else
          now = DateTime.utc_now()
          Repo.update_all(query, set: [revoked_by_id: actor, revoked_at: now, updated_at: now])
        end

        enabled
      end)
    else
      _ -> {:error, :unauthorized}
    end
  end

  def set(_, _, _, _, _), do: {:error, :unauthorized}
end
