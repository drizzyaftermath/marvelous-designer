# Scene report: every pattern piece with the name of the fabric on it.
# Run with the execute_python tool, or paste into Plugins > Python Editor.
import utility_api, pattern_api, fabric_api

fabric_names = [fabric_api.GetFabricName(i) for i in range(fabric_api.GetFabricCount(True))]

patterns = []
for i in range(pattern_api.GetPatternCount()):
    fi = pattern_api.GetPatternPieceFabricIndex(i)
    patterns.append({
        "index": i,
        "name": pattern_api.GetPatternPieceName(i),
        "fabric_index": fi,
        "fabric_name": fabric_names[fi] if 0 <= fi < len(fabric_names) else None,
    })

result = {
    "project": utility_api.GetProjectName(),
    "path": utility_api.GetProjectFilePath(),
    "fabrics": fabric_names,
    "patterns": patterns,
}
print(f"{len(patterns)} patterns, {len(fabric_names)} fabrics")
