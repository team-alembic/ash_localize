defmodule AshLocalize.Test.PgTypedItem do
  @moduledoc false

  # Translated attributes that are not strings, where false and 0 are values.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshLocalize.Translations]

  postgres do
    table "pg_typed_items"
    repo(AshLocalize.Test.Repo)
  end

  translations do
    translates [:active, :rank, :price, :released]
    default_locale :en
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
    attribute :active, :boolean, public?: true
    attribute :rank, :integer, public?: true
    attribute :price, :decimal, public?: true
    attribute :released, :date, public?: true
  end

  actions do
    defaults [:read, create: [:name, :active, :rank, :price, :released, :translations]]
  end
end
