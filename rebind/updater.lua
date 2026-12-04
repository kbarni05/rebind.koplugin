local Archiver = require("ffi/archiver")

local Updater = {}

Updater.DEFAULT_REPO = "kbarni05/rebind.koplugin"
Updater.ASSET_NAME = "rebind.koplugin.zip"
Updater.PREFIX = "rebind.koplugin/"

local function trim(text)
    if type(text) ~= "string" then
        return ""
    end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalize_tag(version)
    return (trim(tostring(version or "")):gsub("^[vV]", ""))
end

local function split_suffix(suffix)
    local parts = {}
    if not suffix or suffix == "" then
        return parts
    end
    for chunk in suffix:gmatch("[^%.%-_]+") do
        local num = tonumber(chunk)
        parts[#parts + 1] = num or chunk:lower()
    end
    return parts
end

function Updater.parse_version(version)
    local cleaned = normalize_tag(version)
    local major, minor, patch, rest = cleaned:match("^(%d+)%.(%d+)%.(%d+)(.*)$")
    if not major then
        return nil
    end
    local suffix = rest:gsub("^%-", "")
    return {
        major = tonumber(major),
        minor = tonumber(minor),
        patch = tonumber(patch),
        suffix = split_suffix(suffix),
        raw = cleaned,
    }
end

function Updater.is_newer(current, latest)
    local a = Updater.parse_version(current)
    local b = Updater.parse_version(latest)
    if not a or not b then
        return false
    end
    if a.major ~= b.major then
        return b.major > a.major
    end
    if a.minor ~= b.minor then
        return b.minor > a.minor
    end
    if a.patch ~= b.patch then
        return b.patch > a.patch
    end
    local max_len = math.max(#a.suffix, #b.suffix)
    for i = 1, max_len do
        local av, bv = a.suffix[i], b.suffix[i]
        if av == nil and bv ~= nil then
            return true
        elseif av ~= nil and bv == nil then
            return false
        elseif type(av) == "number" and type(bv) == "number" then
            if av ~= bv then
                return bv > av
            end
        elseif tostring(av) ~= tostring(bv) then
            return tostring(bv) > tostring(av)
        end
    end
    return false
end

function Updater.find_asset(release)
    if type(release) ~= "table" or type(release.assets) ~= "table" then
        return nil
    end
    for _i, asset in ipairs(release.assets) do
        if type(asset) == "table" and asset.name == Updater.ASSET_NAME
            and type(asset.browser_download_url) == "string"
            and asset.browser_download_url:find("^https://") then
            return asset.browser_download_url
        end
    end
    return nil
end

function Updater.release_url(repo)
    return "https://api.github.com/repos/" .. (repo or Updater.DEFAULT_REPO) .. "/releases/latest"
end

function Updater.check(http, current_version, opts)
    opts = opts or {}
    local data, err = http:get_json(Updater.release_url(opts.repo))
    if not data then
        return nil, err or "update check failed"
    end
    local tag = trim(data.tag_name)
    if tag == "" then
        return nil, "no release tag found"
    end
    local download_url = Updater.find_asset(data)
    local newer = Updater.is_newer(current_version, tag)
    return {
        update_available = newer and download_url ~= nil,
        current = normalize_tag(current_version),
        latest = normalize_tag(tag),
        title = trim(data.name) ~= "" and trim(data.name) or tag,
        notes = trim(data.body),
        download_url = download_url,
        html_url = trim(data.html_url),
    }
end

function Updater.safe_relpath(entry_path)
    if type(entry_path) ~= "string" or entry_path:find("\\", 1, true) then
        return nil
    end
    if entry_path:sub(1, #Updater.PREFIX) ~= Updater.PREFIX then
        return nil
    end
    local rel = entry_path:sub(#Updater.PREFIX + 1)
    if rel == "" or rel:sub(-1) == "/" or rel:sub(1, 1) == "/" then
        return nil
    end
    for part in (rel .. "/"):gmatch("([^/]*)/") do
        if part == ".." or part == "." or part == "" then
            return nil
        end
    end
    return rel
end

function Updater.validate_files(files)
    if type(files) ~= "table" then
        return false, "invalid archive"
    end
    if not files["main.lua"] or not files["_meta.lua"] then
        return false, "archive is missing plugin files"
    end
    return true
end

local function ensure_dir(path, mkdir_fn)
    local parts = {}
    local prefix = path:sub(1, 1) == "/" and "/" or ""
    for part in path:gmatch("[^/]+") do
        parts[#parts + 1] = part
        local current = prefix .. table.concat(parts, "/")
        if not current:match("^%a:$") then
            mkdir_fn(current)
        end
    end
end

local function default_mkdir(path)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then
        ok, lfs = pcall(require, "lfs")
    end
    if ok and lfs and lfs.mkdir then
        lfs.mkdir(path)
        return
    end
    os.execute(string.format('mkdir -p "%s" 2>/dev/null', path:gsub('"', '\\"')))
end

local function default_rm_rf(path)
    local ok, ffiutil = pcall(require, "ffi/util")
    if ok and ffiutil and ffiutil.purgeDir then
        ffiutil.purgeDir(path)
        return
    end
    os.execute(string.format('rm -rf "%s" 2>/dev/null', path:gsub('"', '\\"')))
end

local function write_file(path, content)
    local f, err = io.open(path, "wb")
    if not f then
        return false, err
    end
    local ok, werr = f:write(content)
    f:close()
    if not ok then
        return false, werr
    end
    return true
end

function Updater.extract_memory(zip_path)
    local reader = Archiver.Reader:new()
    if not reader:open(zip_path) then
        return nil, "could not open update archive"
    end
    local files = {}
    for entry in reader:iterate() do
        if entry and entry.path and entry.path:sub(-1) ~= "/" then
            local rel = Updater.safe_relpath(entry.path)
            if not rel then
                reader:close()
                return nil, "unsafe archive entry: " .. tostring(entry.path)
            end
            local bytes = reader:extractToMemory(entry.path)
            if type(bytes) ~= "string" then
                reader:close()
                return nil, "could not extract: " .. rel
            end
            files[rel] = bytes
        end
    end
    reader:close()
    local valid, verr = Updater.validate_files(files)
    if not valid then
        return nil, verr
    end
    return files
end

function Updater.install(http, download_url, plugin_dir, opts)
    opts = opts or {}
    if type(download_url) ~= "string" or not download_url:find("^https://") then
        return false, "invalid download url"
    end
    if type(plugin_dir) ~= "string" or plugin_dir == "" then
        return false, "plugin directory unknown"
    end
    local clean_dir = (plugin_dir:gsub("/+$", ""))
    local bytes, err = http:get_binary(download_url)
    if not bytes then
        return false, err or "download failed"
    end

    local zip_path = clean_dir .. ".update.zip"
    local stage_dir = clean_dir .. ".staging"
    local backup_dir = clean_dir .. ".bak"
    local mkdir_fn = opts.mkdir or default_mkdir
    local rm_fn = opts.rm_rf or default_rm_rf
    local rename_fn = opts.rename or os.rename

    local wrote, werr = write_file(zip_path, bytes)
    if not wrote then
        return false, "could not save update: " .. tostring(werr)
    end

    local files, xerr = Updater.extract_memory(zip_path)
    os.remove(zip_path)
    if not files then
        return false, xerr
    end

    rm_fn(stage_dir)
    ensure_dir(stage_dir, mkdir_fn)
    for rel, content in pairs(files) do
        local full = stage_dir .. "/" .. rel
        local parent = full:match("^(.*)/[^/]+$")
        if parent then
            ensure_dir(parent, mkdir_fn)
        end
        local ok, ferr = write_file(full, content)
        if not ok then
            rm_fn(stage_dir)
            return false, "could not write " .. rel .. ": " .. tostring(ferr)
        end
    end

    rm_fn(backup_dir)
    local backed_up, berr = rename_fn(clean_dir, backup_dir)
    if not backed_up then
        rm_fn(stage_dir)
        return false, "could not swap plugin folder: " .. tostring(berr)
    end
    local swapped, serr = rename_fn(stage_dir, clean_dir)
    if not swapped then
        rename_fn(backup_dir, clean_dir)
        rm_fn(stage_dir)
        return false, "could not activate update: " .. tostring(serr)
    end
    rm_fn(backup_dir)
    return true
end

return Updater
