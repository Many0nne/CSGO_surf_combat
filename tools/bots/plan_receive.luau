local net = require("@lune/net")
local fs = require("@lune/fs")
local process = require("@lune/process")
local out = process.args[1]
local parts = {}
local handle
handle = net.serve(34999, function(req)
	if req.method == "POST" then
		table.insert(parts, req.body)
		if req.path == "/end" then
			fs.writeFile(out, table.concat(parts))
			print("écrit", #table.concat(parts))
			require("@lune/task").defer(function()
				handle.stop()
			end)
		end
		return { status = 200, body = "ok" }
	end
	return { status = 404, body = "" }
end)
print("écoute 34999")
