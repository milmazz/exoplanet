defmodule Exoplanet.FiltersTest do
  use ExUnit.Case, async: true

  alias Exoplanet.Filters

  describe "normalize_categories/1" do
    test "passes lists through unchanged" do
      input = %{allow_categories: ["a"], block_categories: ["b"]}
      assert Filters.normalize_categories(input) == input
    end

    test "normalizes allow_categories: :all to []" do
      assert Filters.normalize_categories(%{allow_categories: :all}) ==
               %{allow_categories: []}
    end

    test "normalizes block_categories: :none to []" do
      assert Filters.normalize_categories(%{block_categories: :none}) ==
               %{block_categories: []}
    end

    test "leaves unrelated keys untouched" do
      input = %{allow_categories: :all, strip_images: true, drop_tags: ["x"]}

      assert Filters.normalize_categories(input) ==
               %{allow_categories: [], strip_images: true, drop_tags: ["x"]}
    end

    test "leaves missing keys missing (no defaults inserted)" do
      assert Filters.normalize_categories(%{}) == %{}
    end

    test "raises ArgumentError for allow_categories: :none" do
      assert_raise ArgumentError, ~r/:allow_categories does not accept :none/, fn ->
        Filters.normalize_categories(%{allow_categories: :none})
      end
    end

    test "raises ArgumentError for block_categories: :all" do
      assert_raise ArgumentError, ~r/:block_categories does not accept :all/, fn ->
        Filters.normalize_categories(%{block_categories: :all})
      end
    end

    test "raises ArgumentError for unrecognized atom in allow_categories" do
      assert_raise ArgumentError, ~r/:allow_categories must be a list of strings or :all/, fn ->
        Filters.normalize_categories(%{allow_categories: :foo})
      end
    end

    test "raises ArgumentError for unrecognized atom in block_categories" do
      assert_raise ArgumentError, ~r/:block_categories must be a list of strings or :none/, fn ->
        Filters.normalize_categories(%{block_categories: :foo})
      end
    end
  end

  describe "merge/2" do
    # Populated default filter map used by these tests; co-located here because
    # only the merge/2 tests need it (the rest exercise overrides on top of an
    # empty map via filters/1).
    defp merge_defaults do
      filters(
        allow_categories: ["elixir", "erlang"],
        block_categories: ["personal"],
        excerpt_length: 500
      )
    end

    test "returns defaults when per_feed is nil" do
      assert Filters.merge(merge_defaults(), nil) == merge_defaults()
    end

    test "returns defaults when per_feed is empty" do
      assert Filters.merge(merge_defaults(), %{}) == merge_defaults()
    end

    test "per_feed allow_categories replaces default (does not union)" do
      result = Filters.merge(merge_defaults(), %{allow_categories: ["gleam"]})
      assert result.allow_categories == ["gleam"]
      assert result.block_categories == ["personal"]
    end

    test "per_feed empty allow_categories opts out of the default allowlist" do
      result = Filters.merge(merge_defaults(), %{allow_categories: []})
      assert result.allow_categories == []
      assert result.block_categories == ["personal"]
    end

    test "per_feed block_categories replaces default" do
      result = Filters.merge(merge_defaults(), %{block_categories: ["food"]})
      assert result.block_categories == ["food"]
      assert result.allow_categories == ["elixir", "erlang"]
    end

    test "per_feed strip_images overrides default" do
      result = Filters.merge(merge_defaults(), %{strip_images: true})
      assert result.strip_images == true
    end

    test "per_feed excerpt_length overrides default" do
      result = Filters.merge(merge_defaults(), %{excerpt_length: 200})
      assert result.excerpt_length == 200
    end

    test "per_feed nil values leave the default in place" do
      result =
        Filters.merge(merge_defaults(), %{
          strip_images: nil,
          excerpt_length: nil,
          allow_categories: nil,
          block_categories: nil
        })

      assert result == merge_defaults()
    end

    test "per_feed allow_categories: :all normalizes to []" do
      result = Filters.merge(merge_defaults(), %{allow_categories: :all})
      assert result.allow_categories == []
      assert result.block_categories == ["personal"]
    end

    test "per_feed block_categories: :none normalizes to []" do
      result = Filters.merge(merge_defaults(), %{block_categories: :none})
      assert result.block_categories == []
      assert result.allow_categories == ["elixir", "erlang"]
    end

    test "defaults-side allow_categories: :all is also normalized" do
      defaults = filters(allow_categories: :all, block_categories: ["spam"])
      result = Filters.merge(defaults, %{})
      assert result.allow_categories == []
      assert result.block_categories == ["spam"]
    end

    test "defaults-side block_categories: :none is also normalized" do
      defaults = filters(allow_categories: ["elixir"], block_categories: :none)
      result = Filters.merge(defaults, %{})
      assert result.allow_categories == ["elixir"]
      assert result.block_categories == []
    end

    test "raises ArgumentError for per_feed allow_categories: :none" do
      assert_raise ArgumentError, ~r/:allow_categories does not accept :none/, fn ->
        Filters.merge(merge_defaults(), %{allow_categories: :none})
      end
    end

    test "raises ArgumentError for per_feed block_categories: :all" do
      assert_raise ArgumentError, ~r/:block_categories does not accept :all/, fn ->
        Filters.merge(merge_defaults(), %{block_categories: :all})
      end
    end

    test "raises ArgumentError for defaults-side allow_categories: :none" do
      assert_raise ArgumentError, ~r/:allow_categories does not accept :none/, fn ->
        Filters.merge(filters(allow_categories: :none), %{})
      end
    end

    test "raises ArgumentError for defaults-side block_categories: :all" do
      assert_raise ArgumentError, ~r/:block_categories does not accept :all/, fn ->
        Filters.merge(filters(block_categories: :all), %{})
      end
    end
  end

  describe "apply/2 — category filtering" do
    test "no filters: keeps all posts" do
      posts = [post(categories: ["elixir"]), post(categories: nil)]
      assert Filters.apply(posts, filters()) == posts
    end

    test "allow_categories: keeps posts with at least one matching category" do
      keep = post(categories: ["erlang", "otp"])
      drop = post(categories: ["food"])

      assert Filters.apply([keep, drop], filters(allow_categories: ["elixir", "erlang"])) ==
               [keep]
    end

    test "allow_categories: drops posts whose categories are nil" do
      assert Filters.apply([post(categories: nil)], filters(allow_categories: ["elixir"])) == []
    end

    test "allow_categories: comparison is case-insensitive" do
      assert Filters.apply([post(categories: ["elixir"])], filters(allow_categories: ["Elixir"])) ==
               [post(categories: ["elixir"])]
    end

    test "block_categories: drops posts with any matching category" do
      keep = post(categories: ["elixir"])
      drop = post(categories: ["elixir", "personal"])

      assert Filters.apply([keep, drop], filters(block_categories: ["personal"])) == [keep]
    end

    test "block_categories: posts with nil categories pass" do
      assert Filters.apply([post(categories: nil)], filters(block_categories: ["personal"])) ==
               [post(categories: nil)]
    end

    test "block_categories: comparison is case-insensitive" do
      assert Filters.apply(
               [post(categories: ["personal"])],
               filters(block_categories: ["Personal"])
             ) ==
               []
    end

    test "allow + block combined: post must match allow AND not match block" do
      keep = post(categories: ["elixir"])
      drop_no_match = post(categories: ["food"])
      drop_blocked = post(categories: ["elixir", "draft"])

      filters = filters(allow_categories: ["elixir"], block_categories: ["draft"])
      assert Filters.apply([keep, drop_no_match, drop_blocked], filters) == [keep]
    end
  end

  describe "apply/2 — strip_images" do
    test ~s|replaces <img alt="X" src="Y"> with <a href="Y">X</a> in body| do
      post = post(body: ~s(<p>before <img alt="cat" src="https://i.example/cat.png"> after</p>))

      [result] = Filters.apply([post], filters(strip_images: true))
      assert result.body =~ ~s(<a href="https://i.example/cat.png">cat</a>)
      refute result.body =~ "<img"
    end

    test "drops images that have no alt attribute" do
      post = post(body: ~s(<p>before<img src="https://i.example/cat.png">after</p>))

      [result] = Filters.apply([post], filters(strip_images: true))
      refute result.body =~ "<img"
      refute result.body =~ "<a href"
    end

    test "does not promote a javascript: src into a clickable link" do
      post = post(body: ~s{<p><img alt="x" src="javascript:alert(1)"></p>})

      [result] = Filters.apply([post], filters(strip_images: true))
      # The generated <a href> is exoplanet's own construct, so the scheme
      # allowlist must apply even though this path runs with sanitize_html
      # off — a disallowed scheme drops the href, leaving just the alt text.
      refute result.body =~ "javascript"
      refute result.body =~ "<a "
      assert result.body =~ "x"
    end

    test "image with no src renders alt as plain text" do
      post = post(body: ~s(<p>before <img alt="logo"> after</p>))

      [result] = Filters.apply([post], filters(strip_images: true))
      refute result.body =~ "<img"
      refute result.body =~ "<a "
      assert result.body =~ "logo"
    end

    test "applies the same transformation to summary when present" do
      post = post(summary: ~s(<p><img alt="x" src="https://e/x.png"></p>))

      [result] = Filters.apply([post], filters(strip_images: true))
      assert result.summary =~ ~s(<a href="https://e/x.png">x</a>)
    end

    test "strip_images: false leaves images intact" do
      post = post(body: ~s(<p><img alt="x" src="https://e/x.png"></p>))

      [result] = Filters.apply([post], filters(strip_images: false))
      assert result.body =~ "<img"
    end

    test "leaves nil body and summary alone" do
      post = post(body: nil, summary: nil)

      [result] = Filters.apply([post], filters(strip_images: true))
      assert result.body == nil
      assert result.summary == nil
    end

    test "preserves image-free body byte-identical" do
      html = "<p>plain & simple <br> text</p>"
      post = post(body: html)

      [result] = Filters.apply([post], filters(strip_images: true))
      assert result.body == html
    end

    test "rewrites images nested inside other containers" do
      post = post(body: ~s(<div><figure><img alt="x" src="https://e/x.png"></figure></div>))

      [result] = Filters.apply([post], filters(strip_images: true))
      assert result.body =~ ~s(<a href="https://e/x.png">x</a>)
      refute result.body =~ "<img"
      assert result.body =~ "<figure"
      assert result.body =~ "<div"
    end
  end

  describe "apply/2 — excerpt_length" do
    test "summary already shorter than excerpt_length is left untouched" do
      post = post(body: "<p>full body</p>", summary: "short")
      [result] = Filters.apply([post], filters(excerpt_length: 30))
      assert result.summary == "short"
    end

    test "summary longer than excerpt_length is replaced with truncated text" do
      summary = "<p>" <> String.duplicate("word ", 50) <> "</p>"
      post = post(summary: summary)
      [result] = Filters.apply([post], filters(excerpt_length: 30))
      assert String.length(result.summary) <= 30
      assert String.ends_with?(result.summary, "…")
    end

    test "summary absent: a summary is generated from body" do
      body = "<p>" <> String.duplicate("hello ", 20) <> "</p>"
      post = post(body: body, summary: nil)
      [result] = Filters.apply([post], filters(excerpt_length: 30))
      assert is_binary(result.summary)
      assert String.length(result.summary) <= 30
      assert String.ends_with?(result.summary, "…")
    end

    test "body is never modified by excerpt_length" do
      body = "<p>" <> String.duplicate("hello ", 20) <> "</p>"
      post = post(body: body, summary: nil)
      [result] = Filters.apply([post], filters(excerpt_length: 30))
      assert result.body == body
    end

    test "excerpt_length: nil leaves summary unchanged" do
      summary = String.duplicate("word ", 50)
      post = post(summary: summary)
      [result] = Filters.apply([post], filters(excerpt_length: nil))
      assert result.summary == summary
    end

    test "truncation breaks at the last whitespace before the limit" do
      post = post(body: "<p>aaa bbb ccc ddd eee</p>", summary: nil)
      [result] = Filters.apply([post], filters(excerpt_length: 10))
      assert String.length(result.summary) <= 10
      assert String.ends_with?(result.summary, "…")
      prefix = String.replace_trailing(result.summary, "…", "") |> String.trim_trailing()
      assert prefix == "" or Regex.match?(~r/^\w+( \w+)*$/, prefix)
    end

    test "truncates multi-byte UTF-8 content at correct grapheme boundary" do
      post = post(body: "<p>你好 abc def ghi</p>", summary: nil)
      [result] = Filters.apply([post], filters(excerpt_length: 11))
      assert String.length(result.summary) <= 11
      assert String.ends_with?(result.summary, "…")
      # Verify break occurred at a whitespace position — prefix must end at
      # a word boundary, not mid-word.
      prefix = String.replace_trailing(result.summary, "…", "") |> String.trim_trailing()

      # Expected: "你好 abc" (or shorter), not "你好 abc def" (over budget) or "你" (no whitespace break)
      refute String.ends_with?(prefix, "d")
      refute String.ends_with?(prefix, "de")
      refute String.ends_with?(prefix, "def")
    end

    test "returns nil summary when body has no extractable text" do
      # Body with only an image and no text content — html_to_text yields "".
      post = post(body: ~s(<p><img src="https://e/x.png"></p>), summary: nil)
      [result] = Filters.apply([post], filters(excerpt_length: 100))

      # nil (not "") so consumers using `summary || body` fall back to body.
      assert result.summary == nil
    end

    test "html-escapes the generated excerpt so consumers can render with raw/1" do
      body = ~s(<p>Code example: <pre>&lt;div class="x"&gt;hello&lt;/div&gt;</pre></p>)
      post = post(body: body, summary: nil)
      [result] = Filters.apply([post], filters(excerpt_length: 200))

      # `LazyHTML.text/1` decodes `&lt;` / `&gt;` back to `<` / `>` — those
      # would break the consumer's layout if not re-escaped before rendering.
      refute result.summary =~ "<div"
      refute result.summary =~ "</div>"
      assert result.summary =~ "&lt;div"
      assert result.summary =~ "&lt;/div&gt;"
    end
  end

  describe "apply/2 — sanitize_html" do
    test "drops the full subtree of a dropped tag from body" do
      post = post(body: "<p>Good</p><iframe src=\"evil.com\"></iframe>")
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "iframe"
      assert result.body =~ "Good"
    end

    test "strips dropped attributes from remaining elements" do
      post = post(body: ~s(<p style="color:red">Text</p>))
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "style"
      assert result.body =~ "Text"
    end

    test "sanitize_html: false leaves content unchanged" do
      body = ~s(<iframe src="evil.com"></iframe><p style="color:red">Text</p>)
      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: false))
      assert result.body == body
    end

    test "per-feed drop_tags replaces the default — iframe survives when only script is dropped" do
      body = "<script>evil()</script><iframe src=\"x.com\"></iframe>"
      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: true, drop_tags: ~w(script)))
      refute result.body =~ "script"
      assert result.body =~ "iframe"
    end

    test "nil body and nil summary pass through unchanged" do
      post = post(body: nil, summary: nil)
      [result] = Filters.apply([post], filters(sanitize_html: true))
      assert result.body == nil
      assert result.summary == nil
    end

    test "empty string body passes through unchanged" do
      post = post(body: "")
      [result] = Filters.apply([post], filters(sanitize_html: true))
      assert result.body == ""
    end

    test "sanitizes before strip_images: iframe removed, img replaced by link" do
      body = ~s(<iframe src="bad.com"></iframe><img src="pic.jpg" alt="Photo">)
      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: true, strip_images: true))
      refute result.body =~ "iframe"
      refute result.body =~ "<img"
      assert result.body =~ ~s(href="pic.jpg")
      assert result.body =~ "Photo"
    end

    test "sanitizes summary field as well as body" do
      post = post(summary: "<script>evil()</script>text")
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.summary =~ "script"
      assert result.summary =~ "text"
    end

    test "drops on* event handler attributes" do
      post =
        post(body: ~s{<img src="https://e/x.png" onerror="alert(1)"><p onclick="x()">T</p>})

      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "onerror"
      refute result.body =~ "onclick"
      assert result.body =~ ~s(src="https://e/x.png")
      assert result.body =~ "T"
    end

    test "drops href/src with a javascript: scheme" do
      post = post(body: ~s{<a href="javascript:alert(1)">link</a><img src="javascript:x()">})
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "javascript"
      assert result.body =~ "link"
    end

    test "drops javascript: scheme hidden behind embedded whitespace" do
      post = post(body: "<a href=\"java\nscript:alert(1)\">link</a>")
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "script:alert"
    end

    test "drops data: URIs in src and srcset" do
      body =
        ~s(<img src="data:text/html;base64,x">) <>
          ~s(<img srcset="https://e/a.png 1x, data:text/html;base64,x 2x">)

      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "data:"
    end

    test "keeps http/https/mailto/tel and relative URLs" do
      body =
        ~s(<a href="https://e/a">a</a><a href="http://e/b">b</a>) <>
          ~s(<a href="mailto:x@e.com">c</a><a href="tel:+15551234567">d</a>) <>
          ~s(<a href="/relative">e</a>)

      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: true))
      assert result.body =~ ~s(href="https://e/a")
      assert result.body =~ ~s(href="http://e/b")
      assert result.body =~ ~s(href="mailto:x@e.com")
      assert result.body =~ ~s(href="tel:+15551234567")
      assert result.body =~ ~s(href="/relative")
    end

    test "drops unsafe schemes in form action and formaction attributes" do
      body =
        ~s{<form action="javascript:alert(1)"><button formaction="javascript:x()">go</button></form>}

      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: true))
      refute result.body =~ "javascript"
      assert result.body =~ "go"
    end

    test "drop_attrs matching is case-insensitive for user-supplied names" do
      post = post(body: ~s(<p style="color:red" class="x">T</p>))
      [result] = Filters.apply([post], filters(sanitize_html: true, drop_attrs: ["Style"]))
      refute result.body =~ "style"
      assert result.body =~ ~s(class="x")
    end

    test "strip_images + sanitize: unsafe img src is not smuggled into the link" do
      post = post(body: ~s{<img alt="x" src="javascript:alert(1)">})
      [result] = Filters.apply([post], filters(sanitize_html: true, strip_images: true))
      refute result.body =~ "javascript"
      refute result.body =~ "<a "
      assert result.body =~ "x"
    end

    test "sanitize_html: false leaves on* attributes and javascript: URLs alone" do
      body = ~s{<a href="javascript:alert(1)" onclick="x()">link</a>}
      post = post(body: body)
      [result] = Filters.apply([post], filters(sanitize_html: false))
      assert result.body == body
    end
  end

  # Filter map with empty/false defaults; pass overrides as a keyword list or map.
  # Starts from `Filters.defaults/0` and turns sanitize_html off so individual
  # tests opt into HTML transformation explicitly.
  defp filters(overrides \\ []) do
    base = %{Filters.defaults() | sanitize_html: false}
    Map.merge(base, Map.new(overrides))
  end

  # Placeholder Post struct; pass a keyword list of overrides to set fields.
  defp post(overrides) do
    defaults = %Exoplanet.Post{
      id: "1",
      feed_url: "https://example.com/feed",
      authors: ["Alice"],
      title: "T",
      body: "<p>body</p>",
      categories: nil,
      published: nil,
      summary: nil
    }

    struct!(defaults, overrides)
  end
end
