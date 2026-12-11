public func main(argc : int, argv : **char) : int {
    var app=ui_dashboard::DashboardApp.make()
    return run_titled(&mut app,argc,argv,"Dashboard")
}
