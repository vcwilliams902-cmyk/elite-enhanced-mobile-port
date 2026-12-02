import struct
import json
import sys

def get_mesh_data(path):
    with open(path, 'rb') as f:
        data = f.read()
    
    version = struct.unpack('<HH', data[:4])[0]
    chunk_type = struct.unpack('<I', data[4:8])[0]
    chunk_count = struct.unpack('<I', data[8:12])[0]
    
    json_start = data.find(b'JSON')
    if json_start == -1:
        print("JSON chunk not found")
        return
    
    json_data_start = json_start + 8
    length = struct.unpack('<I', data[json_start+4:json_start+8])[0]
    json_data = json.loads(data[json_data_start : json_data_start + length].decode('utf-8'))
    
    nodes = json_data.get('nodes', [])
    meshes = json_data.get('meshes', [])
    accessors = json_data.get('accessors', [])
    buffer_views = json_data.get('buffer_views', [])
    buffers = json_data.get('buffers', [])

    mesh_to_accessor = {}
    for i, m in enumerate(meshes):
        mesh_to_accessor[i] = m.get('indices')

    results = []
    for i, node in enumerate(nodes):
        if 'mesh' in node:
            mesh_idx = node['mesh']
            mesh_entry = meshes[mesh_idx]
            idx_accessor_idx = mesh_to_accessor[mesh_idx]
            
            for prim in mesh_entry.get('primitives', []):
                pos_attr = prim.get('attributes', {}).get('POSITION')
                if pos_attr is not None:
                    bbox = prim.get('boundingBox')
                    results.append({
                        "node_name": node.get("name"),
                        "mesh_index": mesh_idx,
                        "bounding_box": bbox,
                        "position": node.get("translation"),
                        "rotation": node.get("rotation"),
                        "scale": node.get("scale")
                    })
                    break
    
    print(json.dumps(results, indent=2))

if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port/assets/models/starter_ship.glb"
    get_mesh_data(path)
