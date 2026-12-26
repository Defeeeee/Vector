import MapKit
import UIKit

/// Un comentario del instructor sobre el mapa, con el número que lleva en la lista.
struct NotaEnElMapa: Equatable { var numero: Int; var punto: Punto; var resuelta: Bool }

final class NotaAnotada: NSObject, MKAnnotation {
    let nota: NotaEnElMapa
    let coordinate: CLLocationCoordinate2D
    init(_ n: NotaEnElMapa) { nota = n; coordinate = .init(latitude: n.punto.lat, longitude: n.punto.lon) }

    /// Un globo con el número: la punta marca el lugar, arriba a la derecha para no tapar el punto.
    var imagen: UIImage {
        let lado: CGFloat = 28
        return UIGraphicsImageRenderer(size: .init(width: lado, height: lado)).image { _ in
            let r = CGRect(x: 1, y: 1, width: lado - 2, height: lado - 2)
            let forma = UIBezierPath(roundedRect: r, byRoundingCorners: [.topLeft, .topRight, .bottomRight], cornerRadii: .init(width: 13, height: 13))
            (nota.resuelta ? UIColor(white: 0.45, alpha: 1) : UIColor(Tema.cian)).setFill()
            forma.fill()
            UIColor(Tema.noche).setStroke(); forma.lineWidth = 1.5; forma.stroke()
            let t = NSAttributedString(string: "\(nota.numero)", attributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold), .foregroundColor: UIColor(Tema.noche)])
            let s = t.size()
            t.draw(at: .init(x: (lado - s.width) / 2, y: (lado - s.height) / 2))
        }
    }
    static let corrimiento = CGPoint(x: 15, y: -15)
}
