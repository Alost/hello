import os
import sys

app = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'app.py')
os.execv(sys.executable, [sys.executable, app, *sys.argv[1:]])
