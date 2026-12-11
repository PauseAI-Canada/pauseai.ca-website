defmodule PauseAiCa.Repo.Migrations.AddChapterPageReview do
  use Ecto.Migration

  def change do
    alter table(:chapter_pages) do
      add :review, :map
    end
  end
end
