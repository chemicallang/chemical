public func main(argc : int, argv : **char) : int {
    var app=ui_settings::SettingsApp.make()
    return unsafe(run_titled(&mut app,argc,argv,"Settings"))
}
