defmodule AshLocalize.Test.TranslatedForeignKey do
  @moduledoc false
  # Translates `category_id`, the attribute `belongs_to` adds, so the translations
  # extension is seen to run after the Ash transformer that adds it. Translating a
  # foreign key is not a real use, but it is the simplest attribute another
  # transformer adds.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshLocalize.Translations]

  translations do
    translates [:name, :category_id]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  relationships do
    belongs_to :category, AshLocalize.Test.Category, public?: true
  end
end
