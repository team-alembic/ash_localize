defmodule AshLocalize.Test.ActorLocaleMedia do
  @moduledoc false
  # Takes the locale from the actor, for its translated values and its formatted ones
  # alike, so the tests can show both follow one locale rule.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshLocalize.Translations]

  translations do
    translates [:name]
    default_locale :en
    locales [:en, :es, :fr]
    actor_locale {AshLocalize.Test.ActorLocale, :from_actor}
  end

  # A table per test process, so tests running at once do not see each other's rows.
  ets do
    private? true
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
    attribute :views, :float, public?: true
  end

  calculations do
    calculate :formatted_views,
              :string,
              {AshLocalize.Calculations.FormatNumber,
               field: :views, actor_locale: {AshLocalize.Test.ActorLocale, :from_actor}}
  end

  actions do
    defaults [:read, create: [:name, :views, :translations]]
  end
end
