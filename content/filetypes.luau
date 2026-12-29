-- File extensions are pack vocabulary; text/source are native storage formats.
-- PEM text carries no authority; ATMO records are interpreted by the pack UI.
return {
    types = {
        { extension = "md", format = "text", creatable = true },
        { extension = "disl", format = "source", creatable = true },
        { extension = "atmo", format = "text", creatable = true },
        { extension = "pem", format = "text", creatable = true },
        { extension = "app", format = "text", creatable = false, editable = false },
        { extension = "rd", format = "text", creatable = false, editable = false },
        { extension = "HC", format = "text", reader = "strange_disk", creatable = false },
    },
}
