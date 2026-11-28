defmodule AshLocalize.Test.ExtendedMediaReversed do
  @moduledoc false
  # Translations beside extensions that add attributes, as AshPaperTrail and AshArchival
  # do, with the extensions listed in the other order.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [
      AshLocalize.Translations,
      AshLocalize.Test.AddTitle,
      AshLocalize.Test.SoftArchive,
      AshLocalize.Test.AttributeSnapshot
    ]

  translations do
    translates [:name, :title]
    default_locale :en
    locales [:en, :es, :fr]
  end

  # A table per test process, so tests running at once do not see each other's rows.
  ets do
    private? true
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  actions do
    default_accept :*
    defaults [:read, :create, :update]

    update :archive do
      accept []
      change set_attribute(:archived_at, &DateTime.utc_now/0)
    end

    update :put_translation do
      argument :locale, :string, allow_nil?: false
      argument :translation, :map, allow_nil?: false
      change AshLocalize.Changes.PutTranslation
      require_atomic? false
    end
  end
end
