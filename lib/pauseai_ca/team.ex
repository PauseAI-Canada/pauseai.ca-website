defmodule PauseAiCa.Team do
  @moduledoc """
  The people in the "Organisation and Team" section of the 2027 outlook (pages 20–21),
  in that document's order. Portraits come from the same pages.
  """

  @core [
    %{
      id: "muhammad-zane",
      name: "Muhammad Zane",
      url: "https://mo3.ca/",
      role: {"Interim Executive Director", "Directeur général par intérim"},
      duty:
        {"As the Interim Executive Director, Muhammad will lead organizational direction, operations, and partnerships.",
         "À titre de directeur général par intérim, Muhammad dirigera l’orientation de l’organisation, les opérations et les partenariats."},
      bio:
        {"Muhammad Zane co-founded Latent Minds, a non-profit studying the welfare of AI systems. He founded PauseAI Toronto and is Interim Executive Director at PauseAI Canada, where he works on strategy for unilateral and multilateral pause initiatives. He also advises Pacing Research on the economics of slowing frontier AI and Risk and Rewards (RAR) on how middle powers can navigate the concentration of power in space.",
         "Muhammad Zane a cofondé Latent Minds, un organisme sans but lucratif qui étudie le bien-être des systèmes d’IA. Il a fondé PauseAI Toronto et dirige PauseIA Canada par intérim, où il travaille à la stratégie des initiatives de pause unilatérales et multilatérales. Il conseille aussi Pacing Research sur l’économie d’un ralentissement de l’IA de pointe, et Risk and Rewards (RAR) sur la façon dont les puissances moyennes peuvent composer avec la concentration du pouvoir dans l’espace."}
    },
    %{
      id: "daniel-austin",
      name: "Daniel Austin",
      url: "https://www.linkedin.com/in/danielqaustin/",
      role: {"Operations Manager", "Gestionnaire des opérations"},
      duty:
        {"As the Operations Manager, Daniel will work with Muhammad on operations, scaling, and organizational setup.",
         "À titre de gestionnaire des opérations, Daniel travaillera avec Muhammad aux opérations, à la croissance et à la mise en place de l’organisation."},
      bio:
        {"Daniel is a management consultant and operator with experience in tech, the public sector, and public policy. He currently works as a strategy and operations consultant at Constellation Software (TSX 60), and prior to that worked as a public sector consultant at Nous Group specializing in organization in the public sector and economic policy.",
         "Daniel est consultant en gestion et gestionnaire, avec une expérience en technologie, dans le secteur public et en politiques publiques. Il est actuellement consultant en stratégie et en opérations chez Constellation Software (TSX 60). Auparavant, il était consultant auprès du secteur public chez Nous Group, spécialisé en organisation du secteur public et en politique économique."}
    },
    %{
      id: "etienne-langlois",
      name: "Étienne Langlois",
      url: "https://www.linkedin.com/in/%C3%A9tienne-langlois/",
      role: {"Government Relations Lead", "Responsable des relations gouvernementales"},
      duty:
        {"As Government Relations Lead, Étienne is responsible for owning our policy stream until we hire a full-time government relations lead.",
         "À titre de responsable des relations gouvernementales, Étienne pilote notre volet politique jusqu’à l’embauche d’une personne à temps plein."},
      bio:
        {"Étienne brings advocacy and mobilization experience to PauseAI Canada. He previously served as full-time Vice-President for the Fédération étudiante collégiale du Québec (FECQ), representing over 80,000 post-secondary students to provincial officials, and was part of the government relations team of AI Governance and Safety Canada (AIGS). As an organizer at AI Safety Montréal, he runs courses and events that make AI risk and governance accessible to non-specialist audiences.",
         "Étienne apporte à PauseIA Canada son expérience en défense des droits et en mobilisation. Il a été vice-président à temps plein de la Fédération étudiante collégiale du Québec (FECQ), où il représentait plus de 80 000 étudiantes et étudiants auprès des responsables provinciaux, et a fait partie de l’équipe des relations gouvernementales de Gouvernance et sécurité de l’IA Canada (AIGS). Au sein de Sécurité IA Montréal, il organise des cours et des événements qui rendent les risques et la gouvernance de l’IA accessibles aux non-spécialistes."}
    },
    %{
      id: "alexander-chalk",
      name: "Alexander Chalk",
      url: "https://alexchalk.net/",
      role: {"Policy Lead", "Responsable des politiques"},
      duty:
        {"As Policy Lead, Alexander is responsible for owning our policy stream until we make a full-time hire.",
         "À titre de responsable des politiques, Alexander pilote notre volet politique jusqu’à une embauche à temps plein."},
      bio:
        {"Alex left software development to complete a Master's at the Norman Paterson School of International Affairs, graduating in 2025. His research essay proposal on “AI Crisis Preparation for States” won an Ontario Graduate Scholarship, and the project was co-supervised by Ben Bucknall, Chapter Lead on the International AI Safety Report 2026. He formerly studied Philosophy at Oxford University (1st Class Honours).",
         "Alex a quitté le développement logiciel pour faire une maîtrise à la Norman Paterson School of International Affairs, obtenue en 2025. Son projet d’essai de recherche sur la préparation des États aux crises liées à l’IA (« AI Crisis Preparation for States ») lui a valu une bourse d’études supérieures de l’Ontario et a été codirigé par Ben Bucknall, responsable de chapitre du Rapport international sur la sécurité de l’IA 2026. Il a auparavant étudié la philosophie à l’Université d’Oxford (mention très bien)."}
    },
    %{
      id: "ilyass-mofaddel",
      name: "Ilyass Mofaddel",
      url: "https://www.linkedin.com/in/ilyass-mofaddel/",
      role: {"Community Manager", "Gestionnaire de communauté"},
      duty:
        {"As our Community Manager, Ilyass is responsible for owning our Events and Campus Activism stream until we hire a full-time campus lead.",
         "À titre de gestionnaire de communauté, Ilyass pilote notre volet événements et mobilisation sur les campus jusqu’à l’embauche d’une personne responsable des campus à temps plein."},
      bio:
        {"He runs operations for the Toronto AI Safety Initiative, including local sites for Apart Research’s AI safety sprints. He co-founded Ω Observatory, a Canadian AI risk observatory, with Orpheus Lummis (Horizon Omega). He also co-authored a submission to the federal consultation on AI incident reporting; previously led a policy research team at LexAI; and was research fellow for the NATO Association of Canada.",
         "Il gère les opérations de la Toronto AI Safety Initiative, y compris les sites locaux des sprints de sécurité de l’IA d’Apart Research. Il a cofondé Ω Observatory, un observatoire canadien des risques liés à l’IA, avec Orpheus Lummis (Horizon Omega). Il a aussi cosigné un mémoire pour la consultation fédérale sur le signalement des incidents liés à l’IA, dirigé une équipe de recherche en politiques chez LexAI et été chercheur à l’Association canadienne pour l’OTAN."}
    },
    %{
      id: "olivier-gourment",
      name: "Olivier Gourment",
      url: "https://www.linkedin.com/in/ogourment?originalSubdomain=ca",
      role: {"Senior IT Lead", "Responsable principal des TI"},
      duty:
        {"As senior IT lead, Olivier will maintain our website, tech stack, and support the org with its technology setup as we found and scale.",
         "À titre de responsable principal des TI, Olivier assurera l’entretien du site Web et des outils, et soutiendra l’organisation dans la mise en place de sa technologie à mesure qu’elle grandit."},
      bio:
        {"Olivier has 20 years of experience as a software organizations manager and management coach. He also has extensive experience in grassroots organizing. He has built the website to help volunteers welcome newcomers, sustain participation and grow local groups, using open-source software.",
         "Olivier compte 20 ans d’expérience comme gestionnaire d’organisations logicielles et coach en gestion. Il a aussi une vaste expérience de l’organisation citoyenne. Il a bâti le site Web, avec des logiciels libres, pour aider les bénévoles à accueillir les nouvelles personnes, à soutenir la participation et à faire grandir les groupes locaux."}
    },
    %{
      id: "nicole-evans",
      name: "Nicole Evans",
      url: "https://www.linkedin.com/in/nicole-evans-b6077227a/",
      role: {"Media Head", "Responsable des médias"},
      duty:
        {"As Media Head, Nicole is responsible for owning our Media streams until we hire a full-time media lead.",
         "À titre de responsable des médias, Nicole pilote nos volets médiatiques jusqu’à l’embauche d’une personne à temps plein."},
      bio:
        {"Nicole Evans (BA Hon. in Philosophy, University of Toronto) is the co-founder of the Toronto AI Safety Coffeehouse (TAISCH), an arts & culture organization that hosts in-person showcases featuring local art that grapples with themes relevant to AI risk. In her spare time, she facilitates high-effort philosophy reading groups through The Toronto Society.",
         "Nicole Evans (B.A. spécialisé en philosophie, Université de Toronto) est cofondatrice du Toronto AI Safety Coffeehouse (TAISCH), un organisme artistique et culturel qui présente en personne des œuvres locales abordant des thèmes liés aux risques de l’IA. Dans ses temps libres, elle anime des groupes de lecture philosophique exigeants au sein de The Toronto Society."}
    },
    %{
      id: "sophia-wan",
      name: "Sophia Wan",
      url: "https://www.linkedin.com/in/navarhontes/",
      role: {"Operations Lead", "Responsable des opérations"},
      duty:
        {"As an operations lead, Sophia is responsible for supporting operations across all elements of PauseAI Canada.",
         "À titre de responsable des opérations, Sophia soutient les opérations de l’ensemble de PauseIA Canada."},
      bio:
        {"Sophia has researched AI over- and under-reliance and is a former LASR technical AI safety research fellow. She also founded University of Toronto Effective Altruism and was formerly Head of Curriculum (Summer Intensives) for the Toronto AI Safety Initiative. She holds an HBSc in Computer Science with a minor in Math from the University of Toronto.",
         "Sophia a mené des recherches sur la confiance excessive ou insuffisante envers l’IA et a été boursière de recherche technique en sécurité de l’IA à LASR. Elle a aussi fondé le groupe d’altruisme efficace de l’Université de Toronto et a été responsable du programme (formations intensives d’été) de la Toronto AI Safety Initiative. Elle est titulaire d’un baccalauréat spécialisé en informatique, avec mineure en mathématiques, de l’Université de Toronto."}
    },
    %{
      id: "dorothy-evaskevich",
      name: "Dorothy Evaskevich",
      url: "https://www.linkedin.com/in/dorothy-evaskevich-561aa126/",
      role: {"Corporate Governance Lead", "Responsable de la gouvernance"},
      duty:
        {"As Corporate Governance Lead for PauseAI, Dorothy looks forward to contributing her experience and skills to support the organization’s development, effectiveness, and long-term sustainability.",
         "À titre de responsable de la gouvernance, Dorothy se réjouit de mettre son expérience et ses compétences au service du développement, de l’efficacité et de la pérennité de l’organisation."},
      bio:
        {"Dorothy brings experience in corporate governance, board service, organizational leadership, strategic communications, and conflict management across the private and not-for-profit sectors. She has served on several not-for-profit boards. Her professional background includes leadership roles as Director of Marketing and Communications for Alberta Ballet and as a director of a family-owned real estate development company.",
         "Dorothy apporte son expérience en gouvernance, en administration, en direction d’organisations, en communications stratégiques et en gestion de conflits, dans les secteurs privé et sans but lucratif. Elle a siégé à plusieurs conseils d’administration d’organismes sans but lucratif. Elle a notamment été directrice du marketing et des communications de l’Alberta Ballet et administratrice d’une entreprise familiale de promotion immobilière."}
    }
  ]

  @board [
    %{
      id: "glen-webster",
      name: "Glen Webster",
      url: "https://www.linkedin.com/in/glenwebster/",
      role: {"Board Director", "Administrateur"},
      bio:
        {"Glen has three decades of experience from CFO to strategist to professor, and has helped startups scale from early stage to billion dollar valuations. He has since shifted his attention to supporting a broad array of organizations, including as a mentor, advisor, or board member.",
         "Glen compte trois décennies d’expérience, de directeur financier à stratège et professeur, et a aidé de jeunes entreprises à passer du démarrage à des valorisations d’un milliard de dollars. Il se consacre maintenant à soutenir un large éventail d’organisations, notamment comme mentor, conseiller ou administrateur."}
    },
    %{
      id: "jeremy-eliosoff",
      name: "Jeremy Eliosoff",
      url: "https://www.linkedin.com/in/jeremy-eliosoff-57a4281/",
      role: {"Current PauseAI Canada Leader", "Leader actuel de PauseIA Canada"},
      bio:
        {"Jeremy founded PauseAI Montreal and leads PauseAI Canada. Jeremy studied studio arts at Concordia University and computer animation at Sheridan College, and has worked in visual effects for film, television and live theatre ever since. He is also a painter.",
         "Jeremy a fondé PauseIA Montréal et dirige PauseIA Canada. Il a étudié les arts plastiques à l’Université Concordia et l’animation par ordinateur au Sheridan College, et travaille depuis en effets visuels pour le cinéma, la télévision et le théâtre. Il est aussi peintre."}
    },
    %{
      id: "irina-tavera",
      name: "Irina Tavera",
      url: "https://www.linkedin.com/in/irina-tavera-04455138/",
      role: {"Director at PauseAI Global", "Directrice à PauseAI Global"},
      bio:
        {"Irina Tavera is the Global Organizing Director at PauseAI. She brings over a decade of experience in strategic partnerships, fundraising, and coalition building, with previous leadership roles at 350.org, Tullie, and The University of Edinburgh.",
         "Irina Tavera est directrice mondiale de l’organisation à PauseAI. Elle apporte plus de dix ans d’expérience en partenariats stratégiques, en collecte de fonds et en création de coalitions, et a occupé des postes de direction à 350.org, à Tullie et à l’Université d’Édimbourg."}
    },
    %{
      id: "joseph-miller",
      name: "Joseph Miller",
      url: "https://www.linkedin.com/in/joseph-miller-991479161/",
      role: {"Current PauseAI UK Leader", "Leader actuel de PauseAI UK"},
      bio:
        {"Joseph is the Founder and Director of PauseAI UK. He is also an AI safety researcher working on mechanistic interpretability and circuit discovery, and took a break from his PhD at Oxford University to pursue work at PauseAI.",
         "Joseph est fondateur et directeur de PauseAI UK. Il est aussi chercheur en sécurité de l’IA, spécialisé en interprétabilité mécaniste et en découverte de circuits, et a interrompu son doctorat à l’Université d’Oxford pour se consacrer à PauseAI."}
    },
    %{
      id: "muhammad-zane",
      name: "Muhammad Zane",
      url: "https://mo3.ca/",
      role: {"Board Director", "Administrateur"}
    }
  ]

  def core(locale), do: Enum.map(@core, &localize(&1, locale))
  def board(locale), do: Enum.map(@board, &localize(&1, locale))

  # Short labels for the About page only; the team page keeps each person's own role.
  @board_overview [
    {"jeremy-eliosoff",
     {"National Leader and Board Director", "Leader national et administrateur"}},
    {"glen-webster", {"Board Director", "Administrateur"}},
    {"irina-tavera", {"Board Director", "Administratrice"}},
    {"joseph-miller", {"Board Director", "Administrateur"}},
    {"muhammad-zane", {"Board Director", "Administrateur"}}
  ]

  def board_overview(locale) do
    for {id, role} <- @board_overview do
      @board |> Enum.find(&(&1.id == id)) |> Map.put(:role, role) |> localize(locale)
    end
  end

  @doc "Everyone once, core team first."
  def everyone(locale), do: Enum.uniq_by(core(locale) ++ board(locale), & &1.id)

  defp localize(person, locale) do
    Map.merge(
      %{role: nil, duty: nil, bio: nil},
      Map.new(person, fn
        {key, {_en, fr}} when locale == "fr" -> {key, fr}
        {key, {en, _fr}} -> {key, en}
        pair -> pair
      end)
    )
  end
end
