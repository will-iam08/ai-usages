# Glass on Windows

AI Usages uses a rounded, per-pixel transparent WPF window. The panel and controls borrow visual cues from Apple's Liquid Glass, but Windows does not run Apple's material or reproduce its optical distortion. What shows through is the live Windows composition; the app does not capture the screen. Text stays separately drawn and Windows accessibility settings take precedence.

## References and trade-offs

- [Apple's Landmarks sample](https://developer.apple.com/documentation/swiftui/landmarks-building-an-app-with-liquid-glass) and [materials guidance](https://developer.apple.com/design/human-interface-guidelines/materials) show where glass helps: controls and navigation above quieter content. [Apple's motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion) emphasizes useful feedback and reduced motion.
- [Microsoft's WPF Acrylic sample](https://github.com/microsoft/Windows.UI.Composition-Win32-Samples/blob/master/dotnet/WPF/AcrylicEffect/README.md) demonstrates a Win2D acrylic overlay on an image. It is not a drop-in live desktop backdrop for this app.
- [Microsoft's transient DWM backdrop](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwm_systembackdrop_type) is the system Acrylic path on Windows 11. Setting the backdrop attribute in a prototype was not enough to verify the effect on the layered WPF window. The production panel does not enable that unverified path.
- The [MIT-licensed WPF Liquid Glass demo](https://github.com/dragosniamtu/WPF-Liquid-Glass-Effect) uses a shader and window or desktop capture. We reviewed it as a reference, not a dependency. AI Usages does not use its capture or shader code.

See [testing](TESTING.md) for reproducible checks.
