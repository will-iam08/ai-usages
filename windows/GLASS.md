# Glass on Windows

AI Usages uses a rounded, per-pixel transparent WPF window. The panel and controls borrow visual cues from Apple's Liquid Glass, but Windows does not run Apple's material or reproduce its optical distortion. What shows through is the live Windows composition; the app does not capture the screen. Text stays separately drawn and Windows accessibility settings take precedence.

## References and trade-offs

- [Apple's Landmarks sample](https://developer.apple.com/documentation/swiftui/landmarks-building-an-app-with-liquid-glass) and [materials guidance](https://developer.apple.com/design/human-interface-guidelines/materials) show where glass helps: controls and navigation above quieter content. [Apple's motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion) emphasizes useful feedback and reduced motion.
- [Microsoft's WPF Acrylic sample](https://github.com/microsoft/Windows.UI.Composition-Win32-Samples/blob/master/dotnet/WPF/AcrylicEffect/README.md) demonstrates a Win2D acrylic overlay on an image. It is not a drop-in live desktop backdrop for this app.
- [Microsoft's transient DWM backdrop](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwm_systembackdrop_type) is the system Acrylic path on Windows 11. Setting the backdrop attribute in a prototype was not enough to verify the effect on the layered WPF window. The production panel does not enable that unverified path.
- The [MIT-licensed WPF Liquid Glass demo](https://github.com/dragosniamtu/WPF-Liquid-Glass-Effect) uses a shader and window or desktop capture. We reviewed it as a reference, not a dependency. AI Usages does not use its capture or shader code.

See [testing](TESTING.md) for reproducible checks.

## What a refraction prototype proved

A separate experiment on Windows bent lines in an app-owned synthetic backdrop while keeping the text on a different layer. More than 21,000 pixels changed within its lens, and none outside. Changing the synthetic scene changed the result. This was an experiment, not the material shipped in AI Usages.

[CreateHostBackdropBrush](https://learn.microsoft.com/en-us/uwp/api/windows.ui.composition.compositor.createhostbackdropbrush) lets the system compositor sample the host backdrop without giving the app the image. On the MSI, the public compositor accepted Gaussian blur, grayscale, and saturation but rejected the Direct2D displacement effect ID. [Microsoft's Win2D effect table](https://microsoft.github.io/Win2D/WinUI3/html/N_Microsoft_Graphics_Canvas_Effects.htm) documents displacement and custom pixel shaders as unavailable in Composition. This does not rule out lensing an app-owned image. It does rule out shipping the attempted desktop path as native refraction. AI Usages still does not read or record the desktop.
