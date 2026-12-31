fn main() {
    println!("cargo:rustc-link-arg=-Wl,-ObjC");
    println!("cargo:rerun-if-changed=native");
    let mut build = cc::Build::new();
    for item in std::fs::read_dir("native").unwrap() {
        let path = item.unwrap().path();
        if path.extension().is_some_and(|x| x == "m") {
            build.file(path);
        }
    }
    if std::env::var("PROFILE").unwrap() == "debug" {
        build.define("SNIPS_TEST", None);
    }
    build.flag("-fobjc-arc").flag("-fblocks").compile("snips");
    for name in [
        "AppKit",
        "CoreGraphics",
        "ScreenCaptureKit",
        "UniformTypeIdentifiers",
        "ImageIO",
    ] {
        println!("cargo:rustc-link-lib=framework={name}");
    }
}
