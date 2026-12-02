import sys
import pprint
print("--- SYNC MODULES ---")
pprint.pprint([m for m in sys.modules if 'reports' in m])
print("--- ALL MODULES ---")
pprint.pprint(list(sys.modules.keys()))
