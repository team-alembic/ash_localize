defmodule AshLocalize.Test.Booking do
  @moduledoc false
  # A booking in PostgreSQL, whose stay is an `interval`.

  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "bookings"
    repo(AshLocalize.Test.Repo)
  end

  attributes do
    uuid_primary_key :id
    attribute :stay, AshLocalize.Types.Duration, public?: true
  end

  actions do
    defaults [:read, create: [:stay], update: [:stay]]
  end
end
