# Versión desplegada (US-0708). bin/deploy la escribe en REVISION; sin fichero, "dev"
revision_file = Rails.root.join("REVISION")
Rails.configuration.x.revision = (revision_file.read.strip.presence if revision_file.exist?) || "dev"
