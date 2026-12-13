--- Prepares the download package before installation
--- Documentation: https://mise.jdx.dev/tool-plugin-development.html#preinstall-hook
--- @param ctx {version: string, runtimeVersion: string} Context
--- @return table
function PLUGIN:PreInstall(ctx)
    local raw_version = ctx.version or "latest"
    local version = tostring(raw_version):gsub("^v", "")

    -- Open WebUI is provisioned hermetically via uv + Python 3.12 inside PostInstall.
    return {
        version = version,
    }
end