import sys

if "--detect-hardware" in sys.argv:  # before the heavy imports: must work without the venv's packages
    from .hardware import main as _hw

    sys.exit(_hw(sys.argv[1:]))

from .cli import main

sys.exit(main())
