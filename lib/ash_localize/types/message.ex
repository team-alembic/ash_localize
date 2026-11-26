defmodule AshLocalize.Types.Message do
  @moduledoc """
  An `Ash.Type` for a [MessageFormat 2](https://messageformat.unicode.org/) message,
  validated when it is cast.

  For a message an application keeps as data, such as a translation its editors write.
  Casting parses the value with `Localize.Message.parse/2`, so a message that is not
  valid MF2 syntax, or that breaks TR35's data-model rules (a `.match` with no `*`
  variant, a variable declared twice), fails the action rather than the page that
  later formats it.

  Stored as the message's source, as written, so it works on every Ash data layer and
  a form shows and edits it unchanged. A `Localize.Message.Parsed` struct casts to its
  source. Format a stored message with `Localize.Message.format/3`, or parse it once
  with `Localize.Message.parse/2` to format it many times.

  A message is not a code from a vocabulary, so this type is not an
  `AshLocalize.CodeType`: an atom is rejected rather than taken as a message.

  ## Errors

  A message that is not valid is rejected with the error
  `"is not a valid MF2 message: %{detail}"`, where `detail` says what is wrong. The
  message is fixed text, so an application can translate it with `detail` as a
  binding.

  ## Loading

  A stored value is loaded as it is, without being parsed, so a row written before
  the attribute held validated messages is still readable.

  Referenced as `:message` once the short type names are registered — see the README.
  """

  use Ash.Type

  alias Localize.Message.Parsed

  @invalid_message "is not a valid MF2 message: %{detail}"

  @impl Ash.Type
  def storage_type(_constraints), do: :string

  @impl Ash.Type
  def cast_input(nil, _constraints), do: {:ok, nil}
  def cast_input(%Parsed{source: source}, _constraints), do: {:ok, source}

  def cast_input(value, _constraints) when is_binary(value) do
    case Localize.Message.parse(value) do
      {:ok, _parsed} ->
        {:ok, value}

      {:error, exception} ->
        {:error, message: @invalid_message, detail: Exception.message(exception)}
    end
  end

  def cast_input(_value, _constraints), do: {:error, message: "is not a message string"}

  @impl Ash.Type
  def cast_stored(nil, _constraints), do: {:ok, nil}
  def cast_stored(value, _constraints) when is_binary(value), do: {:ok, value}
  def cast_stored(_value, _constraints), do: :error

  @impl Ash.Type
  def dump_to_native(nil, _constraints), do: {:ok, nil}
  def dump_to_native(value, _constraints) when is_binary(value), do: {:ok, value}
  def dump_to_native(_value, _constraints), do: :error
end
