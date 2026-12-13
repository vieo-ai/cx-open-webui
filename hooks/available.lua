--- Query available versions from PyPI for open-webui
--- Documentation: https://mise.jdx.dev/tool-plugin-development.html#available-hook
function PLUGIN:Available(ctx)
    local http = require("http")
    local json = require("json")

    local resp, err = http.get({ url = "https://pypi.org/pypi/open-webui/json" })
    if err ~= nil then
        error("Failed to fetch open-webui metadata from PyPI: " .. err)
    end
    if resp.status_code ~= 200 then
        error("PyPI returned status " .. resp.status_code)
    end

    local data = json.decode(resp.body)
    local latest_ver = data.info and data.info.version
    local semvers = {}

    for ver, _ in pairs(data.releases or {}) do
        if ver:match("^%d+%.%d+%.%d+$") and ver ~= latest_ver then
            table.insert(semvers, ver)
        end
    end

    table.sort(semvers, function(a, b)
        local a1, a2, a3 = a:match("^(%d+)%.(%d+)%.(%d+)$")
        local b1, b2, b3 = b:match("^(%d+)%.(%d+)%.(%d+)$")
        a1, a2, a3 = tonumber(a1), tonumber(a2), tonumber(a3)
        b1, b2, b3 = tonumber(b1), tonumber(b2), tonumber(b3)
        if a1 ~= b1 then
            return a1 > b1
        end
        if a2 ~= b2 then
            return a2 > b2
        end
        return a3 > b3
    end)

    local versions = {}
    if latest_ver then
        table.insert(versions, { version = latest_ver })
    end

    local limit = math.min(#semvers, 20)
    for i = 1, limit do
        table.insert(versions, { version = semvers[i] })
    end

    return versions
end