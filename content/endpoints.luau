-- The authority mounts these routes under /api/v0/pack/lunatic/tfs.
return {
    { name = "status", method = "GET", path = "/status", public = true },
    { name = "round", method = "GET", path = "/round", scope = "tfs_api.summary" },
    {
        name = "announce",
        method = "POST",
        path = "/announce",
        scope = "tfs_api.announce",
        body = "text",
    },
}
