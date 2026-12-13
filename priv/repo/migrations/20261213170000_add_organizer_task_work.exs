defmodule PauseAiCa.Repo.Migrations.AddOrganizerTaskWork do
  use Ecto.Migration

  def change do
    alter table(:organizer_tasks) do
      add :work, :map, null: false, default: %{}
    end
  end
end
