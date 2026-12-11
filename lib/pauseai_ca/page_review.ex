defmodule PauseAiCa.PageReview do
  @moduledoc "Adapts website review actions to the pinned Phoenix CMS document contract."
  alias PhoenixCMS.DocumentReview

  def sync(nil, id, source), do: DocumentReview.new(id, :markdown, source)
  def sync(%{"source" => source} = doc, _id, source), do: doc

  def sync(doc, _id, source) do
    {:ok, updated} = DocumentReview.edit(doc, doc["revision"], "source-sync", source)
    updated
  end

  def apply_action(doc, actor, operation, params) do
    rev = number(params["revision"])
    id = params["annotation_id"]
    body = params["body"] || ""
    replacement = params["replacement"] || ""

    cond do
      rev != doc["revision"] ->
        {:error, :conflict}

      not is_binary(body) or byte_size(body) > 8000 ->
        {:error, :invalid}

      not is_binary(replacement) or byte_size(replacement) > 64000 ->
        {:error, :invalid}

      operation == "comment" ->
        with {:ok, first, last} <- range(doc["source"], params) do
          if params["kind"] == "suggestion",
            do: DocumentReview.suggest(doc, rev, actor, first, last, replacement, body),
            else: DocumentReview.comment(doc, rev, actor, first, last, body)
        end

      operation == "reply" ->
        DocumentReview.reply(doc, rev, actor, id, body)

      operation == "resolve" ->
        DocumentReview.resolve(doc, rev, actor, id)

      operation == "accept" ->
        DocumentReview.decide(doc, rev, actor, id, :accept)

      operation == "reject" ->
        DocumentReview.decide(doc, rev, actor, id, :reject)

      true ->
        {:error, :invalid}
    end
  end

  defp range(source, params) do
    first = number(params["start"])
    last = number(params["end"])
    quote = params["quote"] || ""

    cond do
      not is_binary(quote) or quote == "" ->
        {:error, :empty}

      first >= 0 and last > first and
          Enum.slice(String.codepoints(source), first, last - first) |> Enum.join() == quote ->
        {:ok, first, last}

      true ->
        PhoenixCMSWeb.Anchors.locate(source, quote)
    end
  end

  defp number(n) when is_integer(n), do: n

  defp number(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, ""} -> n
      _ -> -1
    end
  end

  defp number(_), do: -1
end
