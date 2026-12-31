local snippet = require("util.lsp_snippet")

local function item(kind, text)
  return { kind = kind, insertTextFormat = 2, textEdit = { newText = text } }
end

local function rewritten(text, kind)
  local result = { items = { item(kind or 3, text) } }
  snippet.rewrite(result)
  return result.items[1].textEdit.newText
end

describe("lsp_snippet.rewrite", function()
  it("keeps parameter names only", function()
    assert.equals("foo(${1:i}, ${2:b})", rewritten("foo(${1:i int}, ${2:b bool})"))
    assert.equals("bar(${1:fn})", rewritten("bar(${1:fn func()})"))
    assert.equals("f(${1:T})", rewritten("f(${1:T any})"))
    assert.equals("m(${1:ctx})", rewritten("m(${1:ctx context.Context})", 2))
    assert.equals(
      "NewOCSPResponderBase(${1:t}, ${2:i})",
      rewritten("NewOCSPResponderBase(${1:t *testing.T}, ${2:i int})")
    )
  end)

  it("empties placeholders without a name", function()
    assert.equals("x(${1:})", rewritten("x(${1:func() error})"))
    assert.equals("x(${1:})", rewritten("x(${1:chan int})"))
    assert.equals("x(${1:})", rewritten("x(${1:int})"))
  end)

  it("leaves other kinds and plain text alone", function()
    assert.equals("Foo{Bar: ${1:int},", rewritten("Foo{Bar: ${1:int},", 5))
    assert.equals("Foo{Func: ${1:func(at AliasType) error},", rewritten("Foo{Func: ${1:func(at AliasType) error},", 5))
    local result = { items = { { kind = 3, insertTextFormat = 1, textEdit = { newText = "foo(${1:i int})" } } } }
    snippet.rewrite(result)
    assert.equals("foo(${1:i int})", result.items[1].textEdit.newText)
  end)

  it("honors escapes and odd syntax", function()
    assert.equals("x(${1:opts})", rewritten("x(${1:opts interface\\{\\}})"))
    assert.equals("x(${1:${2:y}})", rewritten("x(${1:${2:y}})"))
    assert.equals("x(${1:a int", rewritten("x(${1:a int"))
    assert.equals("x(${1|a,b|})", rewritten("x(${1|a,b|})"))
    assert.equals("x($1, ${2:b})", rewritten("x($1, ${2:b bool})"))
  end)

  it("rewrites insertText, lists and nil", function()
    local result = { { kind = 2, insertTextFormat = 2, insertText = "m(${1:ctx context.Context})" } }
    snippet.rewrite(result)
    assert.equals("m(${1:ctx})", result[1].insertText)
    assert.is_nil(snippet.rewrite(nil))
    assert.same({}, snippet.rewrite({}))
  end)

  it("keeps the snippet parseable", function()
    for _, text in ipairs({ "foo(${1:i int}, ${2:b bool})", "x(${1:int})" }) do
      local ok, parsed = pcall(vim.lsp._snippet_grammar.parse, rewritten(text))
      assert.is_true(ok)
      assert.is_table(parsed)
    end
  end)
end)

describe("lsp_snippet.wrap", function()
  local saved, wrapped, seen

  before_each(function()
    require("vim.lsp")
    saved = vim.lsp.client.request
    seen = {}
    wrapped = snippet.wrap(function(_, method, _, handler, bufnr)
      seen.handler, seen.bufnr = handler, bufnr
      return "ok:" .. method, 7
    end)
  end)

  after_each(function()
    vim.lsp.client.request = saved
    snippet.base, snippet.wrapped = nil, nil
  end)

  local function client(resolved)
    return {
      _resolve_handler = function()
        return resolved
      end,
    }
  end

  local function result()
    return { items = { item(3, "foo(${1:i int})") } }
  end

  it("rewrites for an explicit handler", function()
    local got
    local status, id = wrapped(client(nil), "textDocument/completion", {}, function(_, r)
      got = r
    end, 3)
    seen.handler(nil, result(), {}, nil)
    assert.equals("foo(${1:i})", got.items[1].textEdit.newText)
    assert.equals("ok:textDocument/completion", status)
    assert.equals(7, id)
    assert.equals(3, seen.bufnr)
  end)

  it("rewrites for a resolved handler", function()
    local got
    wrapped(
      client(function(_, r)
        got = r
      end),
      "textDocument/completion",
      {},
      nil,
      3
    )
    seen.handler(nil, result(), {}, nil)
    assert.equals("foo(${1:i})", got.items[1].textEdit.newText)
  end)

  it("passes errors and other methods through", function()
    local err, got = { code = 1 }, result()
    wrapped(client(nil), "textDocument/completion", {}, function(e, r)
      err, got = e, r
    end, 3)
    seen.handler(err, got, {}, nil)
    assert.same({ code = 1 }, err)
    assert.equals("foo(${1:i int})", got.items[1].textEdit.newText)

    local hover = function() end
    wrapped(client(nil), "textDocument/hover", {}, hover, 3)
    assert.equals(hover, seen.handler)
  end)

  it("keeps a missing handler missing", function()
    wrapped(client(nil), "textDocument/completion", {}, nil, 3)
    assert.is_nil(seen.handler)
  end)

  it("arms once and reports a lost wrapper", function()
    assert.is_false(snippet.armed())
    snippet.setup()
    assert.is_true(snippet.armed())
    local armed = vim.lsp.client.request
    snippet.setup()
    assert.equals(armed, vim.lsp.client.request)
    vim.lsp.client.request = function() end
    assert.is_false(snippet.armed())
  end)
end)
