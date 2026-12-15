local layout = require("util.ru_layout")

local function chars(str)
  return vim.fn.split(str:gsub("\\(.)", "%1"), [[\zs]])
end

local function groups(value)
  local list, current, escaped = {}, {}, false
  for char in value:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if escaped then
      current[#current + 1] = char
      escaped = false
    elseif char == "\\" then
      escaped = true
    elseif char == "," then
      list[#list + 1] = table.concat(current)
      current = {}
    else
      current[#current + 1] = char
    end
  end
  list[#list + 1] = table.concat(current)
  return list
end

describe("ru_layout", function()
  it("builds a langmap whose groups match in length", function()
    local ok = pcall(function()
      vim.opt.langmap = layout.langmap
    end)
    assert.is_true(ok)

    local list = groups(layout.langmap)
    assert.equals(2, #list)
    for _, group in ipairs(list) do
      local ru, en = group:match("^(.-);(.*)$")
      assert.is_not_nil(ru)
      assert.equals(#chars(ru), #chars(en))
    end
  end)

  it("maps every Russian key to exactly one Latin key", function()
    local seen = {}
    for _, pair in ipairs(layout.pairs) do
      assert.equals(pair.en, layout.translate(pair.ru))
      assert.is_nil(seen[pair.ru])
      seen[pair.ru] = true
    end
  end)

  it("follows the physical keys", function()
    assert.equals("f", layout.translate("а"))
    assert.equals("i", layout.translate("ш"))
    assert.equals(":", layout.translate("Ж"))
    assert.equals("`", layout.translate("ё"))
    assert.equals("~", layout.translate("Ё"))
    assert.equals(",", layout.translate("б"))
    assert.equals(".", layout.translate("ю"))
    assert.equals('"', layout.translate("Э"))
  end)

  it("keeps every Russian key inside Cyrillic", function()
    for _, pair in ipairs(layout.pairs) do
      assert.equals(2, #pair.ru)
      assert.truthy(pair.ru:byte(1) == 0xD0 or pair.ru:byte(1) == 0xD1)
    end
  end)

  it("leaves Latin and special keys alone", function()
    assert.equals("f", layout.translate("f"))
    assert.equals("\27", layout.translate("\27"))
    assert.equals("\128kr", layout.translate("\128kr"))
  end)

  it("translates getcharstr prompts and wraps only once", function()
    local typed = "а"
    vim.fn.getcharstr = function()
      return typed
    end

    layout.wrap_getcharstr()
    local wrapped = vim.fn.getcharstr
    assert.equals("f", vim.fn.getcharstr())

    typed = "ц"
    assert.equals("w", vim.fn.getcharstr())

    typed = "\27"
    assert.equals("\27", vim.fn.getcharstr())

    layout.wrap_getcharstr()
    assert.equals(wrapped, vim.fn.getcharstr)
  end)
end)
