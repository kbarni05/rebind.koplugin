local Book = require("rebind/book")
local Epub = require("rebind/epub")
local Organize = require("rebind/organize")
local Sidecar = require("rebind/sidecar")

local T = {}

local function fake_doc_settings(initial)
    local store = {}
    for k, v in pairs(initial or {}) do
        store[k] = v
    end
    local ds = { flushed = false }
    function ds:readSetting(key)
        return store[key]
    end
    function ds:saveSetting(key, value)
        store[key] = value
    end
    function ds:flush()
        self.flushed = true
    end
    return ds, store
end

T["epub and kepub formats are recognized as embedded book formats"] = function(a)
    a.eq(Epub.is_epub("/books/Az ajto.epub"), true)
    a.eq(Epub.is_epub("/books/Az ajto.kepub.epub"), true)
    a.eq(Epub.is_epub("/books/Az ajto.kepub"), true)
    a.eq(Book.is_embedded("/books/Az ajto.kepub"), true)
    a.eq(Book.is_supported("/books/Az ajto.kepub.epub"), true)
end

T["compound ebook extensions are preserved when renaming"] = function(a)
    a.eq(Organize.extension("Az ajto.kepub.epub"), ".kepub.epub")
    a.eq(Organize.extension("Egri csillagok.fb2.zip"), ".fb2.zip")
    a.eq(Organize.extension("Book.PDF"), ".PDF")
end

T["common non-epub koreader formats are supported via sidecar while non-books are rejected"] = function(a)
    for _i, path in ipairs({
        "/books/a.pdf", "/books/b.mobi", "/books/c.azw3", "/books/d.fb2",
        "/books/e.fb2.zip", "/books/f.cbz", "/books/g.cbr", "/books/h.djvu",
    }) do
        a.eq(Book.is_supported(path), true, path)
        a.eq(Book.is_embedded(path), false, path)
    end
    a.eq(Book.is_supported("/books/cover.png"), false)
    a.eq(Book.is_supported("/books/photo.jpg"), false)
end

T["sidecar falls back to parsing author and title from filename"] = function(a)
    local title, authors = Sidecar.parse_filename("/books/Szabó Magda - Az ajtó.pdf")
    a.eq(title, "Az ajtó")
    a.eq(authors[1], "Szabó Magda")

    local plain_title, plain_authors = Sidecar.parse_filename("/books/Egri_csillagok.mobi")
    a.eq(plain_title, "Egri csillagok")
    a.eq(#plain_authors, 0)
end

T["sidecar reads and writes metadata fields into koreader doc settings"] = function(a)
    local ds, store = fake_doc_settings()
    local initial = Sidecar.read_metadata("/books/Szabó Magda - Az ajtó.pdf", { doc_settings = ds })
    a.eq(initial.title, "Az ajtó")
    a.eq(initial.authors[1], "Szabó Magda")
    a.eq(initial.sidecar_only, true)

    local ok = Sidecar.rewrite("/books/Szabó Magda - Az ajtó.pdf", {
        title = "Az ajtó",
        authors = { "Szabó Magda" },
        publisher = "Magvető",
        first_published = "1987",
        language = "hu",
        isbn = "9789631411546",
        series = "Életmű",
        series_index = 2,
        genres = { "regény", "klasszikus" },
        description = "Magyar leírás.",
    }, false, { doc_settings = ds })
    a.eq(ok, true)
    a.eq(ds.flushed, true)
    a.eq(store.custom_metadata.title, "Az ajtó")
    a.eq(store.custom_metadata.publisher, "Magvető")
    a.eq(store.doc_props.language, "hu")

    local reloaded = Sidecar.read_metadata("/books/Szabó Magda - Az ajtó.pdf", { doc_settings = ds })
    a.eq(reloaded.publisher, "Magvető")
    a.eq(reloaded.first_published, "1987")
    a.eq(reloaded.isbn_13, "9789631411546")
    a.eq(reloaded.series, "Életmű")
    a.eq(reloaded.series_index, 2)
    a.eq(table.concat(reloaded.genres, "|"), "regény|klasszikus")
    a.eq(reloaded.description, "Magyar leírás.")
end

return T
