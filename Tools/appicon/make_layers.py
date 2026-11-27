# Writes the ShotDex.icon layer SVGs. 1024 canvas; the card is moved down 12 and tilted -6° about the centre.
# Card 560x672 rx64; photo inset 44 (rx 20, concentric), 57% of the card height; three 44pt data bars below (16 apart, 48 from the card bottom).
import os, sys
out = sys.argv[1]; os.makedirs(f"{out}/Assets", exist_ok=True)
T = 'transform="translate(0 12) rotate(-6 512 512)"'
def svg(name, body):
    open(f"{out}/Assets/{name}.svg", "w").write(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><g {T}>{body}</g></svg>')
svg("card",  '<rect x="232" y="176" width="560" height="672" rx="64" fill="#FFFBF5"/>')
svg("photo", '<rect x="276" y="220" width="472" height="384" rx="20" fill="#25272D"/>')
svg("sun",   '<circle cx="624" cy="346" r="84" fill="#FF9A2E"/>')
svg("bars",  '<rect x="276" y="636" width="300" height="44" rx="22" fill="#2A2C31"/>'
             '<rect x="276" y="696" width="360" height="44" rx="22" fill="#B8AA94"/>')
svg("match", '<rect x="276" y="756" width="236" height="44" rx="22" fill="#F08A24"/>')
