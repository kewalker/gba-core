"""Write the reference CPU for src/tb/arm7tdmi_differential_tb.sv.

The reference is the 0.4.0 core (commit 11da6c7) renamed to
arm7tdmi_core_ref, with one fix: an MSR from System to User mode kept stale
R13/R14 in 0.4.0, because the bank save and the bank restore used the same
User/System storage in one clock. User and System share R13/R14.

usage: make-differential-reference.py OUT_SV [COMMIT]
"""
import re
import subprocess
import sys

out = sys.argv[1]
commit = sys.argv[2] if len(sys.argv) > 2 else '11da6c7'
text = subprocess.run(['git', 'show', f'{commit}:src/rtl/cpu/arm7tdmi_core.sv'],
                      capture_output=True, check=True).stdout.decode()
text, renamed = re.subn(r'^module arm7tdmi_core\b', 'module arm7tdmi_core_ref', text, flags=re.M)
old = '            if(bank_restore_mode==cpsr[4:0])begin'
new = ('            if(bank_restore_mode==cpsr[4:0] || {bank_restore_mode,cpsr[4:0]}=={5\'h10,5\'h1f} ||\n'
       '               {bank_restore_mode,cpsr[4:0]}=={5\'h1f,5\'h10})begin')
if renamed != 1 or text.count(old) != 1:
    sys.exit('reference anchors not found')
with open(out, 'w', newline='') as f:
    f.write(text.replace(old, new))
print(f'wrote {out} from {commit}')
