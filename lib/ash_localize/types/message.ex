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

  Format a stored message on a record with `AshLocalize.Calculations.FormatMessage`.

  ## Legacy placeholders

  Gettext's `%{name}` is valid MF2 text, but not a placeholder: MF2 reads `{name}` as
  the literal `name`, so `"Hello %{name}"` formats as `"Hello %name"`. A message
  migrated from Gettext without rewriting its placeholders as `{$name}` therefore
  passes MF2 validation and is wrong on every page. The `:legacy_placeholders`
  constraint decides what happens to one:

    * `:reject`, the default, fails the cast with the error
      `"uses the legacy placeholder %{placeholder}; write a variable as {$name}"`.

    * `:warn` accepts the message and logs a warning naming the placeholder.

    * `:allow` accepts it silently, for a message whose `%{name}` text is meant.

  A placeholder is `%{` followed by a name and `}`, so `%{$count}`, a percent sign
  before an MF2 variable, is not one. The check reads the source, so `%{name}` inside
  a quoted literal counts too; quote it as `{|%|}{name}` to keep it.

      attribute :greeting, :message, constraints: [legacy_placeholders: :warn]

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

  require Logger

  alias Localize.Message.Parsed

  @invalid_message "is not a valid MF2 message: %{detail}"
  @legacy_message "uses the legacy placeholder %{placeholder}; write a variable as {$name}"

  # Gettext's `%{name}`: a bare name, never an MF2 variable (`%{$name}`).
  @legacy_placeholder ~r/%\{\s*[[:alpha:]_][[:alnum:]_]*\s*\}/u

  @constraints [
    legacy_placeholders: [
      type: {:one_of, [:reject, :warn, :allow]},
      default: :reject,
      doc:
        "What to do with a Gettext `%{name}` placeholder, which MF2 reads as text: " <>
          "`:reject` it, `:warn` and accept it, or `:allow` it."
    ]
  ]

  @impl Ash.Type
  def constraints, do: @constraints

  @impl Ash.Type
  def storage_type(_constraints), do: :string

  @impl Ash.Type
  def cast_input(nil, _constraints), do: {:ok, nil}
  def cast_input(%Parsed{source: source}, _constraints), do: {:ok, source}

  def cast_input(value, constraints) when is_binary(value) do
    case Localize.Message.parse(value) do
      {:ok, _parsed} ->
        legacy_placeholders(value, Keyword.get(constraints, :legacy_placeholders, :reject))

      {:error, exception} ->
        {:error, message: @invalid_message, detail: Exception.message(exception)}
    end
  end

  def cast_input(_value, _constraints), do: {:error, message: "is not a message string"}

  defp legacy_placeholders(value, :allow) do
    {:ok, value}
  end

  defp legacy_placeholders(value, handling) do
    case Regex.run(@legacy_placeholder, value) do
      nil -> {:ok, value}
      [placeholder] -> legacy_placeholder(value, placeholder, handling)
    end
  end

  defp legacy_placeholder(value, placeholder, :warn) do
    Logger.warning(
      "AshLocalize message uses the legacy placeholder #{placeholder}, which MF2 reads as text"
    )

    {:ok, value}
  end

  defp legacy_placeholder(_value, placeholder, _reject) do
    {:error, message: @legacy_message, placeholder: placeholder}
  end

  @impl Ash.Type
  def cast_stored(nil, _constraints), do: {:ok, nil}
  def cast_stored(value, _constraints) when is_binary(value), do: {:ok, value}
  def cast_stored(_value, _constraints), do: :error

  @impl Ash.Type
  def dump_to_native(nil, _constraints), do: {:ok, nil}
  def dump_to_native(value, _constraints) when is_binary(value), do: {:ok, value}
  def dump_to_native(_value, _constraints), do: :error
end
