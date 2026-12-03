public func main(argc : int, argv : **char) : int {
    var app=ui_settings::SettingsApp.make()
    return run(&mut app,argc,argv)
}
