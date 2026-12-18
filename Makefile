.PHONY: build install package preview test test-swift test-python snapshots

build:
	./script/swift_coach.sh build --product Aegis -j 4

install:
	bash ./script/package_aegis.sh --install ./dist

package:
	bash ./script/package_aegis.sh --no-install ./dist

preview:
	open -n /Applications/Aegis.app --args --preview

test: test-python test-swift

test-python:
	PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s script -p 'test_*.py'

test-swift:
	./script/swift_coach.sh test -j 4 --disable-xctest --enable-swift-testing

snapshots:
	/Applications/Aegis.app/Contents/MacOS/Aegis --snapshot-preview ./dist/snapshots
