defmodule AshLocalize.Test.AddTitle do
  @moduledoc false
  # An extension that adds an attribute the resource translates. It runs before the
  # translations transformer, as such an extension must.

  defmodule Transformer do
    @moduledoc false
    use Spark.Dsl.Transformer

    alias Ash.Resource.Builder

    @impl Spark.Dsl.Transformer
    def before?(transformer) do
      transformer in [
        AshLocalize.Translations.Transformers.AddTranslations,
        Ash.Resource.Transformers.DefaultAccept,
        Ash.Resource.Transformers.SetTypes
      ]
    end

    @impl Spark.Dsl.Transformer
    def transform(dsl) do
      Builder.add_new_attribute(dsl, :title, :string, public?: true)
    end
  end

  use Spark.Dsl.Extension, transformers: [Transformer]
end
