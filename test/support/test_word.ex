defmodule AshLocalize.Test.Word do
  @moduledoc false
  # A word in PostgreSQL, sorted and compared by `collate/2`.

  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "words"
    repo(AshLocalize.Test.Repo)
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  calculations do
    calculate :collated_name, :string, {AshLocalize.Calculations.Collated, field: :name} do
      argument :locale, :string, allow_nil?: true
    end
  end

  actions do
    defaults [:read, create: [:name]]
  end
end
