defmodule AshLocalize.Test.AttributeSnapshot do
  @moduledoc false
  # Stands in for AshPaperTrail, whose version resource copies the resource's attributes
  # (name, type and constraints) in a transformer that runs after every other one.

  defmodule Transformer do
    @moduledoc false
    use Spark.Dsl.Transformer

    alias Ash.Resource.Info
    alias Spark.Dsl.Transformer

    @impl Spark.Dsl.Transformer
    def after?(_transformer) do
      true
    end

    @impl Spark.Dsl.Transformer
    def transform(dsl) do
      snapshot =
        dsl
        |> Info.attributes()
        |> Enum.map(&{&1.name, &1.type, &1.constraints})

      {:ok, Transformer.persist(dsl, :attribute_snapshot, snapshot)}
    end
  end

  use Spark.Dsl.Extension, transformers: [Transformer]

  alias Spark.Dsl.Extension

  def snapshot(resource) do
    Extension.get_persisted(resource, :attribute_snapshot, [])
  end
end
