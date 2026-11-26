defmodule AshLocalize.Test.EtsWord do
  @moduledoc false
  # A word on another data layer, where `collate/2` fails the query.

  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  actions do
    defaults [:read, create: [:name]]
  end
end
