defmodule AshLocalize.Test.EtsWord do
  @moduledoc false
  # A word on another data layer, where `collate/2` fails the query.

  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets

  # A table per test process, so tests running at once do not see each other's rows.
  ets do
    private? true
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
