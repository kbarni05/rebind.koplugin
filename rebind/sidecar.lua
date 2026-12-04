local Cover = require("rebind/cover")
local Isbn = require("rebind/isbn")
local Organize = require("rebind/organize")

local Sidecar = {}

local SUPPORTED_EXTENSIONS = {
    [".pdf"] = true,
    [".mobi"] = true,
    [".azw"] = true,
    [".azw3"] = true,
    [".fb2"] = true,
    [".fb2.zip"] = true,
    [".cbz"] = true,
    [".cbr"] = true,
    [".djvu"] = true,
    [".rtf"] = true,
    [".chm"] = true,
    [".pdb"] = true,
    [".xps"] = true,
    [".html"] = true,
    [".htm"] = true,
    [".txt"] = true,
}

local function trim(text)
    if type(text) ~= "string" then
        return nil
    end
    local cleaned = (text:gsub("^%s+", ""):gsub("%s+$", ""))
    return cleaned ~= "" and cleaned or nil
end

local function split_lines_or_commas(text)
    local out = {}
    if type(text) == "table" then
        for _i, item in ipairs(text) do
            local cleaned = trim(item)
            if cleaned then
                out[#out + 1] = cleaned
            end
        end
        return out
    end
    if type(text) ~= "string" then
        return out
    end
    local sep = text:find("\n", 1, true) and "\n" or ","
    for part in (text .. sep):gmatch("([^" .. sep .. "]*)" .. sep) do
        local cleaned = trim(part)
        if cleaned then
            out[#out + 1] = cleaned
        end
    end
    return out
end

local function open_doc_settings(path, opts)
    if opts and opts.doc_settings then
        return opts.doc_settings
    end
    local ok, DocSettings = pcall(require, "docsettings")
    if ok and DocSettings and DocSettings.open then
        local opened, ds = pcall(DocSettings.open, DocSettings, path)
        if opened and ds then
            return ds
        end
    end
    return nil
end

function Sidecar.is_supported(path)
    if type(path) ~= "string" then
        return false
    end
    local ext = Organize.extension(Organize.basename(path)):lower()
    return SUPPORTED_EXTENSIONS[ext] == true
end

function Sidecar.parse_filename(path)
    local base = Organize.basename(path or "")
    local ext = Organize.extension(base)
    local stem = ext ~= "" and base:sub(1, #base - #ext) or base
    stem = stem:gsub("_", " ")
    local author, title = stem:match("^(.-)%s+%-%s+(.+)$")
    if author and title and trim(author) and trim(title) then
        return trim(title), { trim(author) }
    end
    return trim(stem), {}
end

local function read_cover_image(ds)
    local path = ds and ds.readSetting and ds:readSetting("rebind_cover_path")
    if type(path) ~= "string" or path == "" then
        return nil
    end
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local bytes = f:read("*a")
    f:close()
    return Cover.describe(bytes)
end

function Sidecar.read_metadata(path, opts)
    opts = opts or {}
    local ds = open_doc_settings(path, opts)
    local custom = ds and ds.readSetting and ds:readSetting("custom_metadata") or {}
    local props = ds and ds.readSetting and ds:readSetting("doc_props") or {}
    if type(custom) ~= "table" then
        custom = {}
    end
    if type(props) ~= "table" then
        props = {}
    end

    local fallback_title, fallback_authors = Sidecar.parse_filename(path)
    local title = trim(custom.title) or trim(props.title) or fallback_title
    local authors = split_lines_or_commas(custom.authors or props.authors)
    if #authors == 0 then
        authors = fallback_authors
    end
    local genres = split_lines_or_commas(custom.keywords or props.keywords)
    local raw_isbn = trim(custom.isbn) or trim(props.isbn)
    local isbn_13 = raw_isbn and Isbn.to_13(raw_isbn) or nil
    local cover_image = opts.cover_image and read_cover_image(ds) or nil

    return {
        title = title,
        authors = authors,
        series = trim(custom.series) or trim(props.series),
        series_index = custom.series_index or props.series_index,
        genres = genres,
        language = trim(custom.language) or trim(props.language),
        publisher = trim(custom.publisher) or trim(props.publisher),
        first_published = trim(custom.first_published) or trim(props.first_published),
        description = trim(custom.description) or trim(props.description),
        isbn_13 = isbn_13,
        has_cover = cover_image ~= nil,
        cover_image = cover_image,
        cover_source = ds and ds.readSetting and ds:readSetting("rebind_cover_source") or nil,
        sidecar_only = true,
    }
end

local function write_cover_file(ds, cover)
    if not (ds and type(ds.sidecar_dir) == "string" and ds.sidecar_dir ~= "") then
        return nil
    end
    local ext = cover.extension or "jpg"
    local dest = ds.sidecar_dir .. "/rebind_cover." .. ext
    local f = io.open(dest, "wb")
    if not f then
        return nil
    end
    f:write(cover.bytes)
    f:close()
    return dest
end

function Sidecar.rewrite(path, changes, _keep_backup, opts)
    local ds = open_doc_settings(path, opts)
    if not ds then
        return false, "could not open KOReader sidecar settings"
    end

    local custom = ds:readSetting("custom_metadata")
    if type(custom) ~= "table" then
        custom = {}
    end
    local props = ds:readSetting("doc_props")
    if type(props) ~= "table" then
        props = {}
    end

    local function set_str(key, val)
        if val == nil then
            return
        end
        local cleaned = trim(val)
        custom[key] = cleaned
        props[key] = cleaned
    end

    set_str("title", changes.title)
    set_str("description", changes.description)
    set_str("language", changes.language)
    set_str("publisher", changes.publisher)
    set_str("first_published", changes.first_published)
    set_str("isbn", changes.isbn)

    if changes.authors ~= nil then
        local joined = type(changes.authors) == "table" and #changes.authors > 0
            and table.concat(changes.authors, "\n") or nil
        custom.authors = joined
        props.authors = joined
    end

    if changes.genres ~= nil then
        local joined = type(changes.genres) == "table" and #changes.genres > 0
            and table.concat(changes.genres, "\n") or nil
        custom.keywords = joined
        props.keywords = joined
    end

    if changes.series ~= nil then
        local series = trim(changes.series)
        custom.series = series
        props.series = series
        custom.series_index = series and changes.series_index or nil
        props.series_index = series and changes.series_index or nil
    end

    if changes.cover and type(changes.cover) == "table" and type(changes.cover.bytes) == "string" then
        local cover_path = write_cover_file(ds, changes.cover)
        if cover_path then
            ds:saveSetting("rebind_cover_path", cover_path)
            ds:saveSetting("rebind_cover_source", changes.cover.url)
        end
    end

    ds:saveSetting("custom_metadata", custom)
    ds:saveSetting("doc_props", props)
    ds:flush()
    return true
end

return Sidecar
