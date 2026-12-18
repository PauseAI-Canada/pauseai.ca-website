defmodule PauseAiCa.CRM.GroupNote do
  use Ecto.Schema
  @primary_key {:id, :binary_id, autogenerate: true}
  schema "group_contact_notes" do
    field :group_id, :binary_id
    field :request_id, :binary_id
    field :membership_id, :binary_id
    field :author_id, :binary_id
    field :body, :string, redact: true
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
