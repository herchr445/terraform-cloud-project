"""Genere la presentation de soutenance (soutenance/soutenance.pptx) avec python-pptx.

Toute la matiere vient de rapport/rapport.tex et du depot : aucun chiffre n'est ajoute ici.
Format 16:9 (13,33 x 7,5 pouces). Lancement, depuis la racine du depot :

    python soutenance/generer_presentation.py

Dependances : python-pptx et Pillow (pip install python-pptx pillow).

Charte : fond blanc casse, titres ardoise, un seul accent ambre fonce (filets, chiffres
cles, en-tetes de tableau), bandeau vertical d'accent sur les diapositives de contenu,
fond ardoise plein pour la diapositive de titre et celle de fin. Les diapositives sans image
ni tableau centrent leur contenu verticalement ; les autres l'ancrent en haut.
"""

from pathlib import Path

from PIL import Image
from pptx import Presentation
from pptx.chart.data import CategoryChartData
from pptx.dml.color import RGBColor
from pptx.enum.chart import XL_CHART_TYPE, XL_LABEL_POSITION
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.util import Emu, Inches, Pt

ICI = Path(__file__).resolve().parent
CAPTURES = ICI.parent / "docs" / "captures"
SORTIE = ICI / "soutenance.pptx"

# Charte
FOND = RGBColor(0xFA, 0xFA, 0xF9)
ARDOISE = RGBColor(0x1F, 0x29, 0x33)
ACCENT = RGBColor(0xB4, 0x53, 0x09)
TEXTE = RGBColor(0x1F, 0x29, 0x33)
GRIS = RGBColor(0x7B, 0x87, 0x94)
CLAIR = RGBColor(0xFA, 0xFA, 0xF9)
FOND_ENCADRE = RGBColor(0xF3, 0xEC, 0xE4)
LIGNE_TABLEAU = RGBColor(0xF2, 0xF2, 0xF0)
POLICE = "Calibri"

LARGEUR, HAUTEUR = Inches(13.333), Inches(7.5)
MARGE_G = Inches(0.75)          # apres le bandeau d'accent
LARGEUR_UTILE = Inches(11.85)
ZONE_HAUT = Inches(1.5)         # sous le filet du titre
ZONE_BAS = Inches(6.85)         # au-dessus du numero de page
DEPOT = "github.com/herchr445/terraform-cloud-project"


# ---------------------------------------------------------------------------
# Outils de mise en page
# ---------------------------------------------------------------------------

def centre(hauteur_bloc):
    """Haut d'un bloc de hauteur donnee, centre entre le filet du titre et le bas utile."""
    return Emu(int(ZONE_HAUT + (ZONE_BAS - ZONE_HAUT - hauteur_bloc) / 2))


def fond(slide, couleur):
    slide.background.fill.solid()
    slide.background.fill.fore_color.rgb = couleur


def rectangle(slide, x, y, w, h, couleur, bordure=None):
    forme = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, x, y, w, h)
    forme.fill.solid()
    forme.fill.fore_color.rgb = couleur
    if bordure is None:
        forme.line.fill.background()
    else:
        forme.line.color.rgb = bordure
        forme.line.width = Pt(1.5)
    forme.shadow.inherit = False
    return forme


def _run(para, contenu, taille, gras=False, couleur=TEXTE, italique=False):
    run = para.add_run()
    run.text = contenu
    run.font.name = POLICE
    run.font.size = Pt(taille)
    run.font.bold = gras
    run.font.italic = italique
    run.font.color.rgb = couleur
    return run


def texte(slide, x, y, w, h, contenu, taille=18, gras=False, couleur=TEXTE,
          align=PP_ALIGN.LEFT, ancre=MSO_ANCHOR.TOP, italique=False):
    """Zone de texte ; `contenu` est une chaine ou une liste de lignes (paragraphes)."""
    zone = slide.shapes.add_textbox(x, y, w, h)
    cadre = zone.text_frame
    cadre.word_wrap = True
    cadre.vertical_anchor = ancre
    cadre.margin_left = cadre.margin_right = Inches(0.05)
    lignes = contenu if isinstance(contenu, list) else [contenu]
    for i, ligne in enumerate(lignes):
        para = cadre.paragraphs[0] if i == 0 else cadre.add_paragraph()
        para.alignment = align
        _run(para, ligne, taille, gras, couleur, italique)
    return zone


def puces(slide, x, y, w, h, elements, taille=18, couleur=TEXTE, espace=10,
          ancre=MSO_ANCHOR.TOP, intertitre=None):
    """Liste a puces. Un element (debut_gras, suite) met son debut en gras.
    `intertitre` ajoute une ligne en accent avant la liste."""
    zone = slide.shapes.add_textbox(x, y, w, h)
    cadre = zone.text_frame
    cadre.word_wrap = True
    cadre.vertical_anchor = ancre
    premier = True
    if intertitre:
        para = cadre.paragraphs[0]
        para.space_after = Pt(12)
        _run(para, intertitre, taille, gras=True, couleur=ACCENT)
        premier = False
    for el in elements:
        para = cadre.paragraphs[0] if premier else cadre.add_paragraph()
        premier = False
        para.space_after = Pt(espace)
        _run(para, "▪  ", taille, couleur=ACCENT)
        if isinstance(el, tuple):
            _run(para, el[0], taille, gras=True, couleur=couleur)
            _run(para, el[1], taille, couleur=couleur)
        else:
            _run(para, el, taille, couleur=couleur)
    return zone


def tableau(slide, x, y, w, lignes, largeurs, taille=16, hauteur_ligne=Inches(0.42),
            hauteur_entete=None):
    """Tableau sobre : en-tete en accent, lignes alternees tres claires, sans bordure."""
    nb_l, nb_c = len(lignes), len(lignes[0])
    hauteur_entete = hauteur_entete or hauteur_ligne
    forme = slide.shapes.add_table(nb_l, nb_c, x, y, w,
                                   hauteur_entete + hauteur_ligne * (nb_l - 1))
    tab = forme.table
    tab.first_row = True
    tab.horz_banding = False
    for j, larg in enumerate(largeurs):
        tab.columns[j].width = larg
    for i, ligne in enumerate(lignes):
        tab.rows[i].height = hauteur_entete if i == 0 else hauteur_ligne
        for j, valeur in enumerate(ligne):
            cell = tab.cell(i, j)
            cell.fill.solid()
            cell.fill.fore_color.rgb = ACCENT if i == 0 else (LIGNE_TABLEAU if i % 2 == 0 else FOND)
            cell.margin_left = cell.margin_right = Inches(0.1)
            cell.margin_top = cell.margin_bottom = Inches(0.04)
            cell.vertical_anchor = MSO_ANCHOR.MIDDLE
            cadre = cell.text_frame
            cadre.word_wrap = True
            para = cadre.paragraphs[0]
            _run(para, valeur, taille, gras=(i == 0 or j == 0),
                 couleur=CLAIR if i == 0 else TEXTE)
    return forme


def image_rognee(slide, fichier, x, y, largeur, rognage=(0, 0, 0, 0)):
    """Insere une capture rognee (pixels gauche, haut, droite, bas), a la largeur donnee."""
    chemin = CAPTURES / fichier if not Path(fichier).is_absolute() else Path(fichier)
    w_px, h_px = Image.open(chemin).size
    g, h, d, b = rognage
    pic = slide.shapes.add_picture(str(chemin), x, y, width=largeur)
    pic.crop_left, pic.crop_top = g / w_px, h / h_px
    pic.crop_right, pic.crop_bottom = d / w_px, b / h_px
    pic.height = int(largeur * (h_px - h - b) / (w_px - g - d))
    return pic


def legende(slide, x, y, w, contenu):
    return texte(slide, x, y, w, Inches(0.5), contenu, taille=14, couleur=GRIS, italique=True)


def notes(slide, phrases):
    slide.notes_slide.notes_text_frame.text = " ".join(phrases)


def diapo_contenu(prs, titre, numero):
    """Diapositive de contenu : fond clair, bandeau d'accent, titre, filet, numero."""
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    fond(slide, FOND)
    rectangle(slide, 0, 0, Pt(12), HAUTEUR, ACCENT)
    texte(slide, MARGE_G, Inches(0.4), LARGEUR_UTILE, Inches(0.8), titre, taille=32,
          gras=True, couleur=ARDOISE, ancre=MSO_ANCHOR.BOTTOM)
    rectangle(slide, MARGE_G, Inches(1.28), Inches(1.2), Pt(3), ACCENT)
    texte(slide, Inches(12.0), Inches(6.95), Inches(1.0), Inches(0.4), str(numero),
          taille=14, couleur=GRIS, align=PP_ALIGN.RIGHT)
    return slide


def diapo_borne(prs):
    """Diapositive de titre ou de fin : fond ardoise plein, texte clair."""
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    fond(slide, ARDOISE)
    return slide


# ---------------------------------------------------------------------------
# Diapositives
# ---------------------------------------------------------------------------

def d01_titre(prs):
    s = diapo_borne(prs)
    texte(s, Inches(1.0), Inches(1.7), Inches(11.3), Inches(0.9), "Projet Terraform 5",
          taille=44, gras=True, couleur=CLAIR)
    texte(s, Inches(1.0), Inches(2.6), Inches(11.3), Inches(0.7),
          "Infrastructure Cloud avec CI/CD", taille=28, couleur=CLAIR)
    rectangle(s, Inches(1.0), Inches(3.55), Inches(1.6), Pt(4), ACCENT)
    texte(s, Inches(1.0), Inches(4.0), Inches(11.3), Inches(1.6), [
        "Rami Herch  —  encadrant : M. Ridha Azizi",
        "EPI Digital School  —  parcours Cloud et Réseaux  —  décembre 2026",
    ], taille=20, couleur=CLAIR)
    texte(s, Inches(1.0), Inches(6.2), Inches(11.3), Inches(0.5), DEPOT, taille=16,
          couleur=RGBColor(0xC8, 0xCE, 0xD4))
    notes(s, [
        "Bonjour. Je vais vous présenter une plateforme web trois tiers, décrite entièrement",
        "en Terraform, déployée sur AWS et pilotée par un pipeline GitHub Actions.",
        "Plutôt que de suivre le plan du rapport, je vais raconter le projet : le problème,",
        "les choix de conception, ce que j'ai prouvé, ce qui a cassé, ce que ça coûte,",
        "et ce que je changerais. Tout ce que je montre est dans le dépôt, que vous pouvez",
        "consulter à l'adresse affichée.",
    ])


def d02_chiffres(prs):
    s = diapo_contenu(prs, "Le projet en quatre chiffres", 2)
    blocs = [
        ("6", "", "modules Terraform, chacun documenté et testé"),
        ("3", "", "environnements, dev, test et prod, construits à partir d'un seul assemblage"),
        ("47", "", "tests terraform test avec mock_provider, sans aucun identifiant AWS"),
        ("0,17", " USD", "pour une démonstration complète : 1 h 19 d'infrastructure, puis destruction"),
    ]
    haut = centre(Inches(3.45))
    largeur = Inches(2.8)
    for i, (nombre, unite, explication) in enumerate(blocs):
        x = MARGE_G + i * Inches(3.0)
        zone = texte(s, x, haut, largeur, Inches(1.3), nombre, taille=54, gras=True,
                     couleur=ACCENT, ancre=MSO_ANCHOR.BOTTOM)
        if unite:
            _run(zone.text_frame.paragraphs[0], unite, 28, gras=True, couleur=ACCENT)
        rectangle(s, x, haut + Inches(1.45), Inches(0.6), Pt(2), ARDOISE)
        texte(s, x, haut + Inches(1.65), largeur, Inches(1.8), explication, taille=18)
    notes(s, [
        "Quatre chiffres résument le projet.",
        "Six modules, parce que chaque brique, réseau, sécurité, équilibreur, calcul, base",
        "et stockage, a son propre code, sa documentation et ses tests.",
        "Trois environnements, mais un seul code : c'est la décision qui structure tout,",
        "j'y reviendrai.",
        "Quarante-sept tests qui tournent dans le pipeline sans jamais toucher à AWS.",
        "Et dix-sept centimes : c'est ce qu'a coûté une démonstration complète, parce que",
        "l'infrastructure est détruite dès qu'elle a servi.",
    ])


def d03_contraintes(prs):
    s = diapo_contenu(prs, "Le besoin et les contraintes", 3)
    hauteur = Inches(3.9)
    haut = centre(hauteur)
    texte(s, MARGE_G, haut, LARGEUR_UTILE, Inches(0.9),
          "Une plateforme web trois tiers hautement disponible sur deux zones : un load "
          "balancer public, des instances privées, une base isolée.", taille=20)
    puces(s, MARGE_G, haut + Inches(1.05), LARGEUR_UTILE, Inches(2.85), [
        ("Aucun rôle IAM : ", "LabRole imposé, pas d'OIDC."),
        ("Volume racine ", "non chiffrable."),
        ("Une SCP ", "bloque une lecture S3."),
        ("50 USD de crédit : ", "destruction après chaque session."),
    ], intertitre="Ce que le Learner Lab impose")
    notes(s, [
        "Le besoin est classique : un équilibreur de charge public, des instances privées",
        "derrière lui, et une base de données que rien ne peut joindre depuis Internet.",
        "Ce qui l'est moins, c'est l'environnement. Le compte AWS Academy interdit de créer",
        "le moindre rôle IAM : le rôle LabRole est imposé, et le pipeline ne peut pas utiliser",
        "OIDC. Il refuse les volumes EBS racine chiffrés : un volume chiffré provoque",
        "Client.InternalError. Et une politique de l'organisation, une SCP, interdit",
        "s3:GetBucketObjectLockConfiguration, une lecture dont Terraform a besoin pour gérer un",
        "bucket. Enfin, le crédit est de cinquante dollars : l'infrastructure est détruite après",
        "chaque session.",
        "Aucune de ces contraintes n'a été contournée : chacune est documentée, avec sa",
        "compensation et ce qui changerait sur un compte standard.",
    ])


def d04_architecture(prs):
    s = diapo_contenu(prs, "Architecture cible", 4)
    # Le schema est limite par la hauteur (rapport 1911 x 1168) : il occupe toute la hauteur
    # disponible sous le titre, centre horizontalement.
    hauteur_img = Inches(6.0)
    largeur_img = int(hauteur_img * 1911 / 1168)
    x = int((LARGEUR - largeur_img) / 2)
    s.shapes.add_picture(str(ICI / "architecture.png"), x, Inches(1.4), height=hauteur_img)
    notes(s, [
        "Voici le schéma, le même que dans le rapport, généré à partir du même code.",
        "Trois niveaux sur deux zones : public, application, base de données, chacun avec sa",
        "propre table de routage. C'est le routage qui isole la base, pas seulement les pare-feux.",
        "Seul l'équilibreur est public ; la base n'a aucune route sortante.",
        "Il n'y a qu'une NAT, un arbitrage de coût assumé : si sa zone tombe, les instances de",
        "l'autre zone perdent leur accès sortant, mais le site continue de répondre.",
    ])

def d05_decision(prs):
    s = diapo_contenu(prs, "La décision qui structure tout", 5)
    texte(s, MARGE_G, Inches(1.6), LARGEUR_UTILE, Inches(0.9),
          "Un seul assemblage, trois environnements : main.tf, variables.tf et outputs.tf "
          "sont identiques, seules les valeurs des variables changent.", taille=20)
    tableau(s, MARGE_G, Inches(2.75), Inches(11.0), [
        ["Paramètre", "dev", "test", "prod"],
        ["instance_type", "t3.micro", "t3.micro", "t3.small"],
        ["min_size / max_size", "2 / 2", "2 / 3", "2 / 4"],
        ["db_multi_az", "false", "false", "true"],
        ["alb_deletion_protection", "false", "false", "true"],
        ["enable_assets_bucket", "false", "false", "true"],
    ], [Inches(4.4), Inches(2.2), Inches(2.2), Inches(2.2)], taille=18,
        hauteur_ligne=Inches(0.5))
    texte(s, MARGE_G, Inches(6.0), LARGEUR_UTILE, Inches(0.5),
          "Contrôlé à chaque exécution du pipeline par scripts/check-env-parity.sh.",
          taille=16, couleur=GRIS, italique=True)
    notes(s, [
        "C'est la décision dont tout le reste découle.",
        "Les trois environnements partagent exactement le même code : la production",
        "exécute donc ce qui a été validé en développement, pas une copie qui aurait divergé.",
        "Toute différence passe par une variable, et un script fait échouer le pipeline si un",
        "fichier diverge d'un environnement à l'autre.",
        "La production n'a jamais été déployée, faute de crédit, mais elle est validée et",
        "planifiée à chaque exécution.",
    ])


def d06_etat(prs):
    s = diapo_contenu(prs, "L'état Terraform", 6)
    hauteur = Inches(3.6)
    puces(s, MARGE_G, centre(hauteur), LARGEUR_UTILE, hauteur, [
        "Un état séparé par environnement",
        "Verrouillage natif, sans DynamoDB",
        "Bucket versionné et chiffré",
        "Créé hors Terraform, par script",
    ], espace=16, taille=24)
    notes(s, [
        "L'état est séparé par environnement : un backend S3 partagé, avec une clé par",
        "environnement, dev/, test/ et prod/terraform.tfstate. Un destroy sur dev ne peut donc",
        "pas toucher prod.",
        "Le verrouillage utilise la fonction native de S3, apparue avec Terraform 1.11 :",
        "use_lockfile crée un objet .tflock, ce qui évite une table DynamoDB. Le pipeline ajoute",
        "une protection : jamais deux apply simultanés sur un même environnement.",
        "Le bucket est versionné, chiffré et fermé au public : un état écrasé reste récupérable.",
        "Il est créé hors Terraform, par le script bootstrap-backend.ps1, une fois par compte,",
        "parce que Terraform ne peut pas créer le bucket de son propre état : il doit exister",
        "avant le premier init, et un destroy qui le supprimerait effacerait l'état de tous les",
        "environnements.",
    ])


def d07_cascade(prs):
    s = diapo_contenu(prs, "La cascade de sécurité", 7)
    puces(s, MARGE_G, Inches(1.5), LARGEUR_UTILE, Inches(2.1), [
        ("Internet \u2192 ALB : ", "ports 80 et 443"),
        ("ALB \u2192 instances : ", "source = Security Group, pas une IP"),
        ("Instances \u2192 base : ", "port 3306 uniquement"),
        ("Aucune règle SSH, ", "aucune sortie sur la base"),
    ], espace=6)
    largeur = Inches(10.4)
    x = int(MARGE_G + (LARGEUR_UTILE - largeur) / 2)
    encadre = rectangle(s, x, Inches(3.75), largeur, Inches(1.75), FOND_ENCADRE, bordure=ACCENT)
    cadre = encadre.text_frame
    cadre.word_wrap = True
    cadre.vertical_anchor = MSO_ANCHOR.MIDDLE
    for i, (debut, suite) in enumerate([
        ("SG app  \u2014  ", "règle entrante unique : HTTP 80"),
        ("source = sg-0c4f84d2ec144dc16", "  (le Security Group de l'ALB)"),
    ]):
        para = cadre.paragraphs[0] if i == 0 else cadre.add_paragraph()
        para.alignment = PP_ALIGN.CENTER
        _run(para, debut, 24, gras=True)
        _run(para, suite, 24)
    texte(s, x, Inches(5.6), largeur, Inches(0.4), "capture C20a, rapport section 5",
          taille=14, couleur=GRIS, italique=True, align=PP_ALIGN.CENTER)
    notes(s, [
        "C'est l'affirmation centrale du volet sécurité : chaque étage n'accepte que l'étage",
        "précédent, désigné par son Security Group, jamais par une plage d'adresses.",
        "La seule règle entrante du SG app a pour source sg-0c4f84d2ec144dc16 : c'est",
        "l'identifiant du Security Group de l'ALB, que l'on retrouve dans la console des",
        "load balancers. Une adresse IP connue ne suffit donc pas pour atteindre une instance.",
        "Étage par étage : les instances n'acceptent que le port 80 depuis le SG de l'ALB ; la",
        "base n'accepte que le port 3306, avec pour source le SG app. La base n'a aucune règle",
        "sortante et aucune route vers Internet, et aucun Security Group n'a de règle SSH.",
        "Le port 443 est ouvert pour respecter l'architecture demandée, mais aucun listener",
        "HTTPS n'existe, faute de nom de domaine pour un certificat.",
    ])

def d08_preuves(prs):
    s = diapo_contenu(prs, "Ce qui est prouvé, ce qui ne l'est pas", 8)
    hauteur = Inches(4.6)
    haut = centre(hauteur)
    largeur = Inches(5.6)
    puces(s, MARGE_G, haut, largeur, hauteur, [
        "Cascade de SG, aucun SSH (C20a, C20b).",
        "Base injoignable depuis Internet (C27).",
        "Chiffrement de RDS, de S3 et de l'état.",
        "Aucun secret dans Git (contrôle du dépôt).",
    ], intertitre="Prouvé", espace=12)
    x = MARGE_G + largeur + Inches(0.6)
    rectangle(s, x - Inches(0.3), haut, Pt(1.5), hauteur, GRIS)
    zone = s.shapes.add_textbox(x, haut, largeur, hauteur)
    cadre = zone.text_frame
    cadre.word_wrap = True
    para = cadre.paragraphs[0]
    para.space_after = Pt(12)
    _run(para, "Ce qui reste à démontrer", 18, gras=True, couleur=ACCENT)
    for point, etat, preuve in [
        ("Session SSM : ", "jamais ouverte.", "une session ouverte, capturée"),
        ("Scaling CPU : ", "jamais déclenché.", "une charge contrôlée"),
        ("Volume racine : ", "non chiffré (lab).", "encrypt_root_volume = true hors lab"),
    ]:
        para = cadre.add_paragraph()
        para.space_after = Pt(2)
        _run(para, "\u25AA  ", 18, couleur=ACCENT)
        _run(para, point, 18, gras=True)
        _run(para, etat, 18)
        para = cadre.add_paragraph()
        para.space_after = Pt(12)
        _run(para, "     \u2192 pour le prouver : " + preuve, 16, couleur=GRIS, italique=True)
    notes(s, [
        "Cette diapositive est volontairement inconfortable.",
        "À gauche, ce que j'ai prouvé par une capture ou une commande sur l'infrastructure réelle :",
        "la cascade de Security Groups sur les captures C20a et C20b, l'absence d'accès SSH sur",
        "C20a, la base injoignable sur C27, le chiffrement, et l'absence de secret dans Git.",
        "À droite, ce que je n'ai pas démontré. Je n'ai jamais ouvert de session SSM : l'accès",
        "administratif est une affirmation de conception, seule l'absence de SSH est prouvée.",
        "La politique de scaling par CPU existe, mais aucune charge ne l'a déclenchée, et le",
        "volume racine n'est pas chiffré parce que le lab le refuse ; les données, elles, le sont.",
        "Pour le prouver : ouvrir une session SSM depuis la console, capture à l'appui ; générer",
        "une charge contrôlée ; passer encrypt_root_volume à true sur un compte AWS standard.",
    ])

def d09_pipeline(prs):
    s = diapo_contenu(prs, "Le pipeline", 9)
    puces(s, MARGE_G, Inches(1.5), LARGEUR_UTILE, Inches(2.3), [
        ("Trois jobs : ", "tests, validation, déploiement"),
        ("Deux contrôles statiques ", "avant tout appel AWS"),
        ("Plan publié ", "et commenté sur la pull request"),
        ("Déploiement manuel : ", "approbation obligatoire sur test et prod"),
    ], espace=6)
    # C07 : bandeau de resultat, puis enchainement des jobs
    bandeau = image_rognee(s, "C07_pipeline_vert.png", MARGE_G, Inches(3.85), LARGEUR_UTILE,
                           (440, 340, 45, 431))
    graphe = image_rognee(s, "C07_pipeline_vert.png", MARGE_G,
                          bandeau.top + bandeau.height + Inches(0.08), LARGEUR_UTILE,
                          (440, 578, 45, 154))
    legende(s, MARGE_G, graphe.top + graphe.height + Inches(0.08), LARGEUR_UTILE,
            "C07 : Success en 44 s, 3 artefacts ; les 6 tests de modules puis les 3 validate "
            "réussissent, apply n'est pas exécuté.")
    notes(s, [
        "Trois jobs : les tests des six modules, sans identifiant, puis validate sur dev, test",
        "et prod, puis apply.",
        "Pour chaque environnement, il vérifie le format, refuse toute ressource IAM,",
        "vérifie que les trois environnements sont identiques, puis calcule le plan, publié en",
        "artefact et commenté sur la pull request.",
        "Le déploiement n'est jamais automatique : il faut un déclenchement manuel, et pour",
        "test et prod, l'approbation d'un relecteur via les environments GitHub.",
        "Une limite assumée : le job apply recalcule son plan au lieu d'appliquer celui qui a",
        "été relu. En local, en revanche, j'ai bien appliqué le plan relu tel quel.",
    ])

def d10_qualite(prs):
    s = diapo_contenu(prs, "La qualité du code", 10)
    hauteur = Inches(3.75)
    haut = centre(hauteur)
    puces(s, MARGE_G, haut, LARGEUR_UTILE, Inches(1.6), [
        ("47 tests terraform test : ", "mock_provider, aucun identifiant AWS."),
        ("Deux contrôles statiques en CI : ", "check-no-iam.sh, check-env-parity.sh."),
    ], espace=14)
    encadre = rectangle(s, MARGE_G, haut + Inches(1.75), LARGEUR_UTILE, Inches(2.0),
                        FOND_ENCADRE, bordure=ACCENT)
    cadre = encadre.text_frame
    cadre.word_wrap = True
    cadre.vertical_anchor = MSO_ANCHOR.MIDDLE
    cadre.margin_left = cadre.margin_right = Inches(0.35)
    para = cadre.paragraphs[0]
    para.alignment = PP_ALIGN.LEFT
    _run(para, "Un piège de conception, corrigé puis verrouillé par un test de non-régression : ",
         18, gras=True)
    _run(para, "une route conditionnelle écrite en bloc dynamic n'est pas supprimée quand on "
         "désactive la NAT.", 18)
    notes(s, [
        "Les quarante-sept tests simulent le provider AWS : ils vérifient la logique de chaque",
        "module sans identifiant et sans rien créer, et ils tournent avant toute action réelle.",
        "L'encadré mérite une précision. Ce piège a été repéré à la relecture du module réseau,",
        "puis corrigé. Le test de non-régression a été écrit après la correction, pour",
        "verrouiller le comportement.",
        "Si l'on me demande pourquoi : c'est un comportement documenté de Terraform, l'argument",
        "route étant en mode attributes as blocks.",
        "Si vous me demandez si un test a détecté un bug, la réponse honnête est non : ces tests",
        "protègent contre une régression, ils n'ont rien découvert.",
    ])


def d11_tests(prs):
    s = diapo_contenu(prs, "Les neuf tests obligatoires", 11)
    tableau(s, MARGE_G, Inches(1.6), LARGEUR_UTILE, [
        ["Test", "Résultat obtenu"],
        ["1. Format", "aucune différence, code retour 0"],
        ["2. Validation", "Success! The configuration is valid."],
        ["3. Plan", "44 ressources à créer, sans erreur"],
        ["4. Accès Web", "page servie par l'ALB"],
        ["5. Répartition", "deux hôtes en alternance, un par zone"],
        ["6. Panne", "service maintenu ; instance arrêtée remplacée par l'ASG"],
        ["7. Auto Scaling", "capacité portée à 3 à la main ; troisième instance saine"],
        ["8. Sécurité DB", "connexion TCP 3306 impossible depuis Internet"],
        ["9. Destruction", "37 ressources détruites ; console vide de toute ressource du projet"],
    ], [Inches(3.0), Inches(8.85)], taille=17, hauteur_ligne=Inches(0.46))
    texte(s, MARGE_G, Inches(6.25), LARGEUR_UTILE, Inches(0.5),
          "Les 44 du plan incluent le module storage, désactivé ensuite à cause de la SCP S3 "
          "(diapositive 12) : 37 ressources déployées puis détruites.",
          taille=14, couleur=GRIS, italique=True)
    notes(s, [
        "Les neuf tests du cahier des charges ont tous donné le résultat attendu.",
        "Deux nuances. Au test 6, c'est le contrôle de santé EC2 de l'Auto Scaling Group qui a",
        "détecté l'instance arrêtée, avant le target group ; pendant ce temps, l'autre zone a",
        "servi seule le trafic.",
        "Au test 7, la capacité a été modifiée à la main, comme le demande le cahier des charges :",
        "il valide l'ajustement du nombre d'instances, pas le déclenchement par la CPU.",
        "Les quarante-quatre ressources du plan sont devenues trente-sept, parce que le module de",
        "stockage a dû être désactivé ; c'est la diapositive suivante.",
    ])


def d12_incidents(prs):
    s = diapo_contenu(prs, "Quand ça casse", 12)
    tableau(s, MARGE_G, Inches(1.6), LARGEUR_UTILE, [
        ["Incident", "Symptôme", "Correction"],
        ["Volume racine chiffré", "Instances terminées au démarrage",
         "Volume racine non chiffré, variable prête"],
        ["Apostrophe dans une description de SG", "CreateSecurityGroup refusé au premier apply",
         "Description corrigée, test de non-régression ajouté"],
        ["Une SCP bloque une lecture S3", "Tout plan échoue (AccessDenied)",
         "Bucket hors état, protégé par script"],
    ], [Inches(3.6), Inches(3.75), Inches(4.5)], taille=18, hauteur_ligne=Inches(1.05),
        hauteur_entete=Inches(0.5))
    texte(s, MARGE_G, Inches(6.05), LARGEUR_UTILE, Inches(0.5),
          "Aucune contrainte contournée : toutes documentées, réversibles par une variable "
          "sur un compte standard.", taille=18, gras=True, couleur=ACCENT)
    notes(s, [
        "Trois problèmes réels, dont un seul connu d'avance : sur le lab, un volume racine",
        "chiffré empêche toute instance de démarrer : elles sont terminées aussitôt avec",
        "Client.InternalError. Son chiffrement est donc désactivé par défaut,",
        "encrypt_root_volume vaut false, et le chiffrement est maintenu sur RDS, S3 et l'état.",
        "Les deux autres sont apparus au premier déploiement. AWS a refusé une apostrophe dans la",
        "description d'un Security Group : CreateSecurityGroup a échoué au premier apply, ce que",
        "les tests simulés ne vérifiaient pas. La description est corrigée, et le test de",
        "non-régression descriptions_charset le vérifie maintenant.",
        "Le plus intéressant est le troisième : une politique du lab interdit une lecture que",
        "Terraform fait sur chaque bucket, si bien que tout plan échoue en AccessDenied dès que",
        "le bucket existe.",
        "J'ai sorti le bucket de l'état sans le supprimer, et un script lui applique les mêmes",
        "protections que le module.",
    ])


def d13_couts(prs):
    s = diapo_contenu(prs, "Ce que ça coûte", 13)
    chiffres = [("3,02 USD", "par jour pour dev"), ("0,17 USD", "pour la démonstration"),
                ("40 %", "du total : la NAT et son IPv4")]
    for i, (valeur, libelle) in enumerate(chiffres):
        y = Inches(1.75) + i * Inches(1.6)
        texte(s, MARGE_G, y, Inches(3.4), Inches(0.8), valeur, taille=40, gras=True,
              couleur=ACCENT)
        texte(s, MARGE_G, y + Inches(0.75), Inches(3.4), Inches(0.5), libelle, taille=18)
    postes = [
        ("Secret Secrets Manager", 0.40), ("EBS gp3 (2 volumes)", 1.28),
        ("Stockage RDS gp3", 2.30), ("IPv4 de la NAT", 3.65), ("IPv4 de l'ALB (2)", 7.30),
        ("RDS db.t3.micro", 12.41), ("EC2 t3.micro (2)", 15.18),
        ("Application Load Balancer", 16.43), ("NAT Gateway", 32.85),
    ]
    donnees = CategoryChartData()
    donnees.categories = [p for p, _ in postes]
    donnees.add_series("USD par mois (estimation)", [v for _, v in postes])
    x = MARGE_G + Inches(3.7)
    graphe = s.shapes.add_chart(XL_CHART_TYPE.BAR_CLUSTERED, x, Inches(1.55),
                                LARGEUR_UTILE - Inches(3.7), Inches(4.75), donnees).chart
    graphe.has_legend = False
    graphe.has_title = True
    graphe.chart_title.text_frame.text = "Coût mensuel estimé de dev, en USD"
    titre = graphe.chart_title.text_frame.paragraphs[0].runs[0].font
    titre.size, titre.bold, titre.name = Pt(16), True, POLICE
    titre.color.rgb = ARDOISE
    serie = graphe.plots[0].series[0]
    graphe.plots[0].gap_width = 60
    for i, point in enumerate(serie.points):
        point.format.fill.solid()
        point.format.fill.fore_color.rgb = ACCENT if postes[i][0] == "NAT Gateway" else ARDOISE
        etiquette = point.data_label
        etiquette.position = XL_LABEL_POSITION.OUTSIDE_END
        cadre = etiquette.text_frame
        cadre.text = f"{postes[i][1]:.2f}".replace(".", ",")
        police = cadre.paragraphs[0].runs[0].font
        police.size, police.name = Pt(14), POLICE
        police.color.rgb = TEXTE
    for axe in (graphe.category_axis, graphe.value_axis):
        axe.tick_labels.font.size = Pt(14)
        axe.tick_labels.font.name = POLICE
        axe.format.line.color.rgb = GRIS
    graphe.value_axis.has_major_gridlines = False
    graphe.value_axis.visible = False
    legende(s, x, Inches(6.35), LARGEUR_UTILE - Inches(3.7),
            "Estimations : tarifs us-east-1 tirés de sources secondaires, à confirmer "
            "avec le AWS Pricing Calculator.")
    notes(s, [
        "Allumé en continu, dev coûterait environ trois dollars par jour, quatre-vingt-douze par",
        "mois. La démonstration complète, une heure dix-neuf, a coûté environ dix-sept centimes.",
        "Le premier poste n'est pas le calcul mais la NAT Gateway : avec son adresse IPv4, elle",
        "pèse quarante pour cent du total. La remplacer par des points de terminaison SSM",
        "coûterait davantage. Ces montants sont des estimations : aucun tarif n'a été relevé",
        "directement dans la grille officielle d'AWS, et je l'indique dans le rapport.",
    ])


def d14_limites(prs):
    s = diapo_contenu(prs, "Limites assumées et perspectives", 14)
    hauteur = Inches(3.2)
    haut = centre(hauteur)
    largeur = Inches(5.6)
    puces(s, MARGE_G, haut, largeur, hauteur, [
        "L'apply du pipeline recalcule le plan.",
        "Scaling CPU et session SSM non éprouvés.",
        "HTTP seulement, faute de domaine.",
        "Rôle LabRole trop large, pas d'OIDC.",
    ], intertitre="Limites", espace=12, taille=20)
    x = MARGE_G + largeur + Inches(0.6)
    rectangle(s, x - Inches(0.3), haut, Pt(1.5), hauteur, GRIS)
    puces(s, x, haut, largeur, hauteur, [
        "Appliquer le fichier tfplan relu.",
        "Montée en charge contrôlée ; capture SSM.",
        "Certificat ACM, listener 443.",
        "Rôle IAM dédié et OIDC hors du lab.",
    ], intertitre="Perspectives", espace=12, taille=20)
    notes(s, [
        "Chaque limite à gauche a sa perspective en face.",
        "La plus importante pour moi est la première : aujourd'hui, ce qui est appliqué peut",
        "différer de ce qui a été relu. La correction consiste à faire appliquer le plan",
        "enregistré, en acceptant qu'il devienne invalide si l'état change entre les deux jobs.",
        "Les autres limites viennent surtout du lab : sur un compte AWS standard, un rôle dédié,",
        "l'identité fédérée et le chiffrement du volume racine s'activent sans réécrire le code.",
        "Deux limites de plus, que je ne détaille pas à l'écran : une seule NAT, et la même plage",
        "d'adresses dans tous les environnements. Les perspectives correspondantes sont une NAT",
        "par zone, et des sous-réseaux calculés par cidrsubnet().",
    ])


def d15_fin(prs):
    s = diapo_borne(prs)
    texte(s, Inches(1.0), Inches(2.3), Inches(11.3), Inches(1.0), "Merci", taille=48,
          gras=True, couleur=CLAIR)
    rectangle(s, Inches(1.0), Inches(3.45), Inches(1.6), Pt(4), ACCENT)
    texte(s, Inches(1.0), Inches(3.8), Inches(11.3), Inches(0.8), "Questions ?", taille=32,
          couleur=CLAIR)
    texte(s, Inches(1.0), Inches(6.2), Inches(11.3), Inches(0.5), DEPOT, taille=18,
          couleur=RGBColor(0xC8, 0xCE, 0xD4))
    notes(s, [
        "Merci de votre attention.",
        "Le dépôt contient le code, la documentation, le rapport et toutes les captures citées.",
        "Je suis prêt à répondre à vos questions, y compris sur ce qui n'a pas été démontré.",
    ])


DIAPOS = [
    d01_titre, d02_chiffres, d03_contraintes, d04_architecture, d05_decision, d06_etat,
    d07_cascade, d08_preuves, d09_pipeline, d10_qualite, d11_tests, d12_incidents,
    d13_couts, d14_limites, d15_fin,
]


def main():
    prs = Presentation()
    prs.slide_width, prs.slide_height = LARGEUR, HAUTEUR
    for fabrique in DIAPOS:
        fabrique(prs)
    prs.save(SORTIE)
    print(f"{SORTIE} : {len(prs.slides)} diapositives")


if __name__ == "__main__":
    main()
