defmodule PauseAiCa.Repo.Migrations.AddEditorialPages do
  use Ecto.Migration

  def change do
    create table(:editorial_pages) do
      add :slug, :text, null: false
      add :locale, :text, null: false
      add :revision, :integer, null: false, default: 0
      add :draft, :map, null: false
      add :published, :map

      timestamps(type: :utc_datetime)
    end

    create unique_index(:editorial_pages, [:slug, :locale])

    create table(:editorial_page_edits) do
      add :page_id, references(:editorial_pages), null: false
      add :actor_id, references(:users, type: :binary_id), null: false
      add :revision, :integer, null: false
      add :action, :text, null: false
      add :content, :map, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:editorial_page_edits, [:page_id, :revision])
  end
end
