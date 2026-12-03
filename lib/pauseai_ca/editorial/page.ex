defmodule PauseAiCa.Editorial.Page do
  use Ecto.Schema

  schema "editorial_pages" do
    field :slug, Ecto.Enum, values: [:home, :about, :strategy, :privacy]
    field :locale, :string
    field :revision, :integer, default: 0
    field :draft, :map
    field :published, :map
    field :reviews, :map, default: %{}

    timestamps(type: :utc_datetime)
  end
end
