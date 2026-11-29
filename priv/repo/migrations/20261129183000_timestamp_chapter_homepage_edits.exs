defmodule PauseAiCa.Repo.Migrations.TimestampChapterHomepageEdits do
  use Ecto.Migration

  def change do
    alter table(:chapter_edits) do
      add :inserted_at, :utc_datetime
    end
  end
end
