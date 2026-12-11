defmodule PauseAiCa.Repo.Migrations.ScopeManagerRoleHistory do
  use Ecto.Migration

  def up do
    alter table(:manager_notifications) do
      add :group_id, :binary_id
    end

    flush()

    # Older notices carried only a display name. Bind only verifiable assignments.
    execute """
    UPDATE manager_notifications n SET group_id = m.group_id
    FROM volunteer_group_managers m WHERE m.id = n.assignment_id
    """

    create index(:manager_notifications, [:group_id, :inserted_at])
  end

  def down do
    drop index(:manager_notifications, [:group_id, :inserted_at])
    alter table(:manager_notifications), do: remove(:group_id)
  end
end
