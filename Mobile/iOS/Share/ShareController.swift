import UIKit
import UniformTypeIdentifiers

final class ShareController:UIViewController {
    private let headline=UILabel(),hint=UILabel(), angle=UITextField(),save=UIButton(type:.system)
    private var item=Idea()
    private var disk:Notebook?
    private var committed=false
    override func viewDidLoad(){
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        view.backgroundColor=UIColor(red:1,green:0.96,blue:0.88,alpha:1)
        let close=UIButton(type:.system);close.setTitle("Cancel",for:.normal);close.addTarget(self,action:#selector(cancel),for:.touchUpInside)
        let brand=UILabel();brand.text="Paper Prompter";brand.font = .systemFont(ofSize:20,weight:.black)
        let bar=UIStackView(arrangedSubviews:[brand,close]);bar.axis = .horizontal
        headline.text="Save to notebook";headline.font = .systemFont(ofSize:29,weight:.bold);headline.numberOfLines=2
        hint.text="Reading the share…";hint.numberOfLines=4;hint.textColor = .secondaryLabel
        angle.placeholder="What caught your eye? (optional)";angle.borderStyle = .roundedRect;angle.heightAnchor.constraint(equalToConstant:52).isActive=true
        save.configuration = .filled();save.setTitle("Save idea",for:.normal);save.tintColor = .black;save.heightAnchor.constraint(equalToConstant:54).isActive=true
        save.isEnabled=false;save.addTarget(self,action:#selector(commit),for:.touchUpInside)
        let stack=UIStackView(arrangedSubviews:[bar,headline,hint,angle,save]);stack.spacing=20;stack.axis = .vertical
        view.addSubview(stack);stack.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:22),stack.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-22),stack.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:20)])
        preferredContentSize=CGSize(width:390,height:390)
        do{disk=try Notebook.local();receive()}catch{hint.text=error.localizedDescription}
    }
    private func receive(){
        let items=(extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers=items.flatMap{$0.attachments ?? []}
        let fallback=items.compactMap{$0.attributedContentText?.string}.joined(separator:" ")
        if let movie=providers.first(where:{$0.hasItemConformingToTypeIdentifier(UTType.movie.identifier)}),let disk {
            let id=item.id
            movie.loadFileRepresentation(forTypeIdentifier:UTType.movie.identifier){ [weak self] url,error in
                do {
                    guard let url else{throw error ?? PaperError("This app didn’t provide a movie. Share a link instead.")}
                    let name=try disk.addMovie(url,to:id)
                    DispatchQueue.main.async {self?.item.reference=name;self?.hint.text="Video file · A copy stays on this phone.";self?.save.isEnabled=true}
                }catch{DispatchQueue.main.async{self?.hint.text=error.localizedDescription}}
            }
            return
        }
        for type in [UTType.url,UTType.plainText,UTType.text] {
            if let provider=providers.first(where:{$0.hasItemConformingToTypeIdentifier(type.identifier)}) {
                provider.loadItem(forTypeIdentifier:type.identifier,options:nil){[weak self] value,_ in
                    var text=(value as? URL)?.absoluteString ?? (value as? String) ?? (value as? NSAttributedString)?.string ?? fallback
                    if let data=value as? Data {text=String(data:data,encoding:.utf8) ?? fallback}
                    let payload=text
                    DispatchQueue.main.async{self?.show(payload)}
                }
                return
            }
        }
        show(fallback)
    }
    private func show(_ text:String){
        guard !text.isEmpty,text.utf8.count<512_000 else{hint.text="Share a link, text, or a short video.";return}
        item=Idea.fromShare(text)
        if let url=Idea.link(item.source){hint.text=(Idea.instagram(url) ? "Instagram":"Web")+" link · Video stays at the source.\n"+item.source}
        else {hint.text=item.notes}
        save.isEnabled=true
    }
    @objc private func commit(){
        do{
            guard let disk else{return}
            item.title=(angle.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            try disk.save(item);committed=true;save.isEnabled=false
            extensionContext?.completeRequest(returningItems:nil)
        }catch{hint.text=error.localizedDescription}
    }
    @objc private func cancel(){
        if !committed && item.reference != nil {try? disk?.remove(item)}
        extensionContext?.cancelRequest(withError:CocoaError(.userCancelled))
    }
}
