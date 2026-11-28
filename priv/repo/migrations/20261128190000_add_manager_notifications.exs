defmodule PauseAiCa.Repo.Migrations.AddManagerNotifications do
  use Ecto.Migration

  def change do
    create table(:manager_notifications, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :assignment_id, :binary_id, null: false
      add :user_id, :binary_id, null: false
      add :actor_id, :binary_id, null: false
      add :group_name, :string, null: false
      add :action, :string, null: false
      add :status, :string, null: false
      add :outcome, :string
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:manager_notifications, [:assignment_id, :action])
    create index(:manager_notifications, [:status, :inserted_at])
  end
end
