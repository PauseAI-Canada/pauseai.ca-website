defmodule PauseAiCa.Repo.Migrations.AddEditorialPassageReviews do
  use Ecto.Migration

  def change do
    alter table(:editorial_pages) do
      add :reviews, :map, default: %{}, null: false
    end
  end
end
