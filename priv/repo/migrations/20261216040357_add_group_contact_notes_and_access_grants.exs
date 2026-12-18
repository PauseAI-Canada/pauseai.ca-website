defmodule PauseAiCa.Repo.Migrations.AddGroupContactNotesAndAccessGrants do
  use Ecto.Migration

  def change do
    create table(:access_grants, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :permission, :string, null: false
      add :resource, :string, null: false
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :granted_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :revoked_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :revoked_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:access_grants, [:user_id, :permission, :resource],
             where: "revoked_at IS NULL"
           )

    create table(:group_contact_notes, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :group_id, references(:volunteer_groups, type: :binary_id, on_delete: :delete_all),
        null: false

      add :author_id, references(:users, type: :binary_id, on_delete: :nilify_all)

      add :membership_id,
          references(:incubator_memberships, type: :binary_id, on_delete: :delete_all)

      add :request_id,
          references(:participation_requests, type: :binary_id, on_delete: :delete_all)

      add :body, :text, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:group_contact_notes, :single_relationship,
             check:
               "num_nonnulls(membership_id, request_id) = 1 AND char_length(body) BETWEEN 1 AND 2000"
           )

    create index(:group_contact_notes, [:group_id, :membership_id, :inserted_at])
    create index(:group_contact_notes, [:group_id, :request_id, :inserted_at])
  end
end
