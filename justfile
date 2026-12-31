set shell := ["zsh", "-cu"]

app_name := "Arto"
dist_dir := "dist"
app_bundle := dist_dir / app_name + ".app"

test:
    swift test

build:
    swift build -c release

build-universal:
    swift build -c release --arch arm64 --arch x86_64
    lipo -info "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/{{app_name}}"

bundle: build
    rm -rf "{{app_bundle}}"
    mkdir -p "{{app_bundle}}/Contents/MacOS" "{{app_bundle}}/Contents/Resources"
    cp .build/release/{{app_name}} "{{app_bundle}}/Contents/MacOS/{{app_name}}"
    cp Resources/Info.plist "{{app_bundle}}/Contents/Info.plist"
    xcrun actool Resources/AppIcon.icon \
        --compile "{{app_bundle}}/Contents/Resources" \
        --output-format human-readable-text \
        --notices --warnings --errors \
        --output-partial-info-plist .build/assetcatalog_generated_info.plist \
        --app-icon AppIcon \
        --include-all-app-icons \
        --enable-on-demand-resources NO \
        --development-region en \
        --target-device mac \
        --minimum-deployment-target 15.0 \
        --platform macosx
    codesign --force --deep --sign - "{{app_bundle}}"

dmg arch="universal" version="":
    ./scripts/package-dmg.sh "{{arch}}" "{{version}}"

release-dmgs version="":
    ./scripts/package-dmg.sh all "{{version}}"

run: bundle
    open "{{app_bundle}}"

install: bundle
    pkill -x {{app_name}} || true
    rm -rf "/Applications/{{app_name}}.app"
    cp -R "{{app_bundle}}" "/Applications/{{app_name}}.app"
    open "/Applications/{{app_name}}.app"

clean:
    rm -rf .build {{dist_dir}}
