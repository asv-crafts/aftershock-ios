//
//  AppDelegate.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 24/03/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import UIKit
import CoreData

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?


    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Override point for customization after application launch.
        let dictionary = Bundle.main.infoDictionary
        let version = (dictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
        Logger.instance.log(message: "AfterShock/iOS \(version)")

        PollScheduler.shared.registerBackgroundTask()
        setupRootTabBar()
        return true
    }

    private func setupRootTabBar() {
        let mainVC: MainViewController
        if let existing = window?.rootViewController as? MainViewController {
            mainVC = existing
        } else {
            let storyboard = UIStoryboard(name: "Main", bundle: nil)
            if let loaded = storyboard.instantiateInitialViewController() as? MainViewController {
                mainVC = loaded
            } else {
                mainVC = MainViewController()
            }
        }

        let consoleNav = UINavigationController(rootViewController: mainVC)
        let areasNav = UINavigationController(rootViewController: AreasViewController())
        let addressBookNav = UINavigationController(rootViewController: AddressBookViewController(mode: .manage))
        let settingsNav = UINavigationController(rootViewController: SettingsViewController())

        if #available(iOS 13.0, *) {
            consoleNav.tabBarItem = UITabBarItem(
                title: NSLocalizedString("Console", comment: ""),
                image: UIImage(systemName: "terminal"),
                tag: 0
            )
            areasNav.tabBarItem = UITabBarItem(
                title: NSLocalizedString("Areas", comment: ""),
                image: UIImage(systemName: "tray.full"),
                tag: 1
            )
            addressBookNav.tabBarItem = UITabBarItem(
                title: NSLocalizedString("Address Book", comment: ""),
                image: UIImage(systemName: "book"),
                tag: 2
            )
            settingsNav.tabBarItem = UITabBarItem(
                title: NSLocalizedString("Settings", comment: ""),
                image: UIImage(systemName: "gear"),
                tag: 3
            )
        } else {
            consoleNav.tabBarItem = UITabBarItem(title: NSLocalizedString("Console", comment: ""), image: nil, tag: 0)
            areasNav.tabBarItem = UITabBarItem(title: NSLocalizedString("Areas", comment: ""), image: nil, tag: 1)
            addressBookNav.tabBarItem = UITabBarItem(title: NSLocalizedString("Address Book", comment: ""), image: nil, tag: 2)
            settingsNav.tabBarItem = UITabBarItem(title: NSLocalizedString("Settings", comment: ""), image: nil, tag: 3)
        }

        let tabBarController = UITabBarController()
        tabBarController.viewControllers = [consoleNav, areasNav, addressBookNav, settingsNav]

        if window == nil {
            window = UIWindow(frame: UIScreen.main.bounds)
        }
        window?.rootViewController = tabBarController
        window?.makeKeyAndVisible()
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
        // Use this method to pause ongoing tasks, disable timers, and invalidate graphics rendering callbacks. Games should use this method to pause the game.
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // Schedule iOS Background App Refresh for the next configured FidoNet poll time.
        PollScheduler.shared.scheduleBackgroundRefreshIfNeeded()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        // Called as part of the transition from the background to the active state; here you can undo many of the changes made on entering the background.
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        // Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.

        // Reload application settings //
        retrieveSettings()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
        // Saves changes in the application's managed object context before the application terminates.
        self.saveContext()
    }

    // MARK: - Core Data stack

    lazy var persistentContainer: NSPersistentContainer = {
        /*
         The persistent container for the application. This implementation
         creates and returns a container, having loaded the store for the
         application to it. This property is optional since there are legitimate
         error conditions that could cause the creation of the store to fail.
        */
        let container = NSPersistentContainer(name: "Aftershock")
        container.loadPersistentStores(completionHandler: { (storeDescription, error) in
            if let error = error as NSError? {
                // Replace this implementation with code to handle the error appropriately.
                // fatalError() causes the application to generate a crash log and terminate. You should not use this function in a shipping application, although it may be useful during development.
                 
                /*
                 Typical reasons for an error here include:
                 * The parent directory does not exist, cannot be created, or disallows writing.
                 * The persistent store is not accessible, due to permissions or data protection when the device is locked.
                 * The device is out of space.
                 * The store could not be migrated to the current model version.
                 Check the error message to determine what the actual problem was.
                 */
                fatalError("Unresolved error \(error), \(error.userInfo)")
            }
        })
        return container
    }()

    // MARK: - Core Data Saving support

    func saveContext () {
        let context = persistentContainer.viewContext
        if context.hasChanges {
            do {
                try context.save()
            } catch {
                // Replace this implementation with code to handle the error appropriately.
                // fatalError() causes the application to generate a crash log and terminate. You should not use this function in a shipping application, although it may be useful during development.
                let nserror = error as NSError
                fatalError("Unresolved error \(nserror), \(nserror.userInfo)")
            }
        }
    }

    private func retrieveSettings() {
        do {
            try SettingsHelper.retrieveSettings()
            if let s = GlobalSettings.instance.settings, let primary = s.primaryAddress {
                Logger.instance.log(message: "Ready: Node \(primary.string4D) -> Boss \(s.uplinkFtnAddress.string4D) (\(s.uplinkInetAddress):\(s.uplinkInetPort))")
            }
            PollScheduler.shared.refreshSchedule()
        } catch let settingsError as SettingsHelper.SettingsError {
            Logger.instance.log(message: SettingsHelper.getErrorMessage(error: settingsError))
            Logger.instance.log(message: NSLocalizedString(
                "Please open the Settings tab to configure your FidoNet node and boss node",
                comment: ""))
            PollScheduler.shared.refreshSchedule()
        } catch {
            Logger.instance.log(message: error.localizedDescription)
        }
    }
}

