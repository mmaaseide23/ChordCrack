#!/usr/bin/env python3
"""Compile the real models, synthesis and session machines with a silent player. No AVFoundation."""
from pathlib import Path
import subprocess
import sys
import tempfile
root = Path(__file__).resolve().parents[2]
if '--audio-audit' in sys.argv:
    with tempfile.TemporaryDirectory(prefix='ear-audio-audit-') as tmp:
        subprocess.run(['xcrun', 'swiftc', '-O', '-parse-as-library', '-module-cache-path', tmp + '/cache',
                        str(root / 'ChordCrack/Models/PlayByEar.swift'),
                        str(root / 'ChordCrack/Services/EarPracticeSound.swift'),
                        str(root / 'scripts/verify-ear-practice/AudioAudit.swift'), '-o', tmp + '/audit'], check=True)
        subprocess.run([tmp + '/audit', tmp + '/wav'], check=True)
    sys.exit(0)
files = ['ChordCrack/Models/PlayByEar.swift', 'ChordCrack/Services/EarPracticeSound.swift', 'ChordCrack/Services/PlayByEarSession.swift']
player = (root / 'ChordCrack/Services/EarPracticePlayer.swift').read_text()
protocol = player[player.index('@MainActor protocol'):player.index('/// Playback time')]
parts = [protocol, (root / 'scripts/verify-ear-practice/Checks.swift').read_text()]
parts += [(root / file).read_text() for file in files]
with tempfile.TemporaryDirectory(prefix='ear-practice-checks-') as tmp:
    source = Path(tmp) / 'Checks.swift'
    source.write_text('\n\n'.join(parts))
    subprocess.run(['xcrun', 'swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', tmp + '/cache', str(source), '-o', tmp + '/checks'], check=True)
    subprocess.run([tmp + '/checks'], check=True)
