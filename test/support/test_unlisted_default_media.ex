defmodule AshLocalize.Test.UnlistedDefaultMedia do
  @moduledoc false

  # The default locale is not among the locales translations are stored for.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshLocalize.Translations]

  ets do
    private? true
  end

  translations do
    translates [:name]
    default_locale :en
    locales [:es, :fr]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  actions do
    defaults [:read, create: [:name, :translations]]
  end
end
