//
//  CoreDataStack.swift
//  UpbitTechAlert
//
//  CoreData 스택 관리
//

import Foundation
import CoreData

/// CoreData 스택 싱글톤
class CoreDataStack {
    static let shared = CoreDataStack()

    /// Persistent Container
    lazy var persistentContainer: NSPersistentContainer = {
        let container = NSPersistentContainer(name: "UpbitTechAlert")

        container.loadPersistentStores { storeDescription, error in
            if let error = error as NSError? {
                // 실제 앱에서는 적절한 에러 처리 필요
                print("CoreData 스토어 로드 실패: \(error), \(error.userInfo)")
            } else {
                print("CoreData 스토어 로드 성공: \(storeDescription.url?.absoluteString ?? "unknown")")
            }
        }

        // 자동 병합 설정
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy

        return container
    }()

    /// 메인 스레드용 컨텍스트
    var viewContext: NSManagedObjectContext {
        return persistentContainer.viewContext
    }

    /// 백그라운드 컨텍스트 생성
    func newBackgroundContext() -> NSManagedObjectContext {
        let context = persistentContainer.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        return context
    }

    /// 컨텍스트 저장
    func saveContext(_ context: NSManagedObjectContext? = nil) {
        let contextToSave = context ?? viewContext

        guard contextToSave.hasChanges else { return }

        do {
            try contextToSave.save()
        } catch {
            let nsError = error as NSError
            print("CoreData 저장 실패: \(nsError), \(nsError.userInfo)")
        }
    }

    /// 저장소 URL (캐시 용량 계산용)
    var storeURL: URL? {
        return persistentContainer.persistentStoreCoordinator.persistentStores.first?.url
    }

    private init() {}
}
