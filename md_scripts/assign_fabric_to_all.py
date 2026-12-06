# Put one fabric on every pattern piece (or only pieces whose name contains NAME_FILTER).
# Edit the settings below, then run with execute_python.
import fabric_api, pattern_api

FABRIC_INDEX = 0      # which fabric (see scene_report.py for the list)
NAME_FILTER = ""      # e.g. "Sleeve" to only change sleeves; "" means all pieces
FACE = 2              # 0 = front, 1 = back, 2 = both

changed, failed = [], []
for i in range(pattern_api.GetPatternCount()):
    name = pattern_api.GetPatternPieceName(i)
    if NAME_FILTER and NAME_FILTER.lower() not in name.lower():
        continue
    if fabric_api.AssignFabricToPattern(FABRIC_INDEX, i, FACE):
        changed.append(name)
    else:
        failed.append(name)

result = {"fabric_index": FABRIC_INDEX, "changed": changed, "failed": failed}
