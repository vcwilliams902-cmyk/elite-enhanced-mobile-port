import struct
import json
import sys

def inspect_glb(path):
    with open(path, 'rb') as f:
        data = f.read()
        header = data[:12]
        if len(header) < 12:
            print('File too small to be a GLB.')
            return
        
        version = struct.unpack('<HH', header[:4])[0]
        print(f'GLTF Version: {version}')
        
        json_start = data.find(b'JSON')
        if json_start != -1:
            json_data_start = json_start + 8
            length = struct.unpack('<I', data[json_start+4:json_start+8])[0]
            
            json_bytes = data[json_data_start : json_data_start + length]
            try:
                json_data = json.loads(json_bytes.decode('utf-8'))
                nodes = json_data.get('nodes', [])
                materials = json_data.get('materials', [])
                print(f'Nodes: {json.dumps(nodes, indent=2)}')
                print(f'Materials: {json.dumps(materials, indent=2)}')
            except Exception as e:
                print(f'Error parsing JSON: {e}')
                print(json_bytes[:200])
        else:
            print('Could not find JSON chunk.')

if __name__ == '__main__':
    path = sys.argv[1] if len(sys.argv) > 1 else '/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port/assets/models/starter_ship.glb'
    inspect_glb(path)
