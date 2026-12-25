package qol

// Brazilian Portuguese names and help lines of the options, for the Painel,
// keyed by the option's config section and key. Kept apart from options.odin
// so upstream changes merge cleanly.
@(private)
painel_pt :: proc(section, key: string) -> (label, help: string, ok: bool) {
	switch section {
	case "speedrun":
		switch key {
		case "timer": return "Cronômetro", "O relógio de jogo no canto superior esquerdo (para speedrun)", true
		case "livesplit": return "LiveSplit", "Deixa o relógio de jogo onde um autosplitter do LiveSplit o lê (docs/livesplit)", true
		}
	case "cheats":
		switch key {
		case "infinite_hp": return "HP infinito", "O HP do grupo fica sempre cheio, no campo e na batalha", true
		case "infinite_ap": return "AP infinito", "O AP do grupo fica sempre cheio na batalha", true
		case "max_zenny": return "Zenny no máximo", "O dinheiro fica em 999.999", true
		case "one_hit": return "Inimigos com 1 HP", "Na batalha os inimigos ficam com 1 HP: qualquer golpe derruba", true
		case "warp_map": return "Teleporte de sala", "Mapa (hex) em que um save recomeça ao ser carregado; Off desliga (o grupo sai de dentro de parede para o chão mais próximo)", true
		}
	case "field":
		switch key {
		case "encounter_rate": return "Encontros", "Batalhas aleatórias: 0 nenhuma, x2 o dobro", true
		case "minimap": return "Minimapa", "Mapa no canto; Select liga e desliga", true
		case "instant_doors": return "Portas rápidas", "Salas já vistas abrem sem carregar", true
		case "dengeki": return "Dengeki", "Loja cortada a sudoeste do Mt. Glom", true
		case "restored_items": return "Itens cortados", "Lojas vendem itens que a versão dos EUA não traz", true
		case "teacher": return "Cão dos combos", "Um cão nas cidades ensina combos de magia", true
		}
	case "battle":
		switch key {
		case "enemy_info": return "Info. de batalha", "No menu de comandos: HP e fraquezas dos inimigos já vistos e os últimos golpes", true
		case "combo_mastery": return "Treino de combos", "Combos feitos encadeiam mais vezes, até sempre", true
		case "speed": return "Velocidade", "Velocidade das batalhas em tempo real", true
		case "quick_turns": return "Turnos rápidos", "Sem espera entre uma ação e outra", true
		case "quick_idle": return "Espera curta", "Sem espera quando a rodada só fica parada", true
		case "quick_victory": return "Vitória rápida", "Contagens curtas; resultados avançam sozinhos", true
		case "hide_damage": return "Esconder dano", "Esconde os números de dano e de cura (desligado: como no original)", true
		case "sure_learn": return "Aprender certo", "Ver uma habilidade inimiga a ensina, sem Guard", true
		case "guard_ap": return "AP ao defender", "Defender na rodada recupera um quinto do AP máximo", true
		case "examine": return "Examinar", "Lista habilidades a aprender no início da batalha", true
		case "identify": return "Identificar", "Scias sabe Identify (dados do inimigo) desde o nível 3", true
		case "combo_command": return "Menu de combos", "Combos na lista de Magia do Special (ou Select)", true
		case "exp_rate": return "EXP", "EXP das batalhas: 0 nenhuma, x2 o dobro", true
		case "zenny_rate": return "Zenny", "Zenny das batalhas: 0 nenhum, x2 o dobro", true
		case "damage_dealt": return "Dano causado", "Dano que o grupo causa", true
		case "damage_taken": return "Dano sofrido", "Dano que o grupo sofre", true
		case "status_rate": return "Efeitos negativos", "Chance dos estados do grupo pegarem nos inimigos", true
		case "ko_hp_loss": return "Perda de HP no KO", "KO tira HP máximo até a pousada, ou o acampamento", true
		case "timed_attacks": return "Ataques no tempo", "Aperte quando o golpe acerta para dano extra", true
		case "timed_parry": return "Aparar", "Aperte quando o ataque inimigo acerta para bloquear", true
		case "balance": return "Rebalancear", "Inimigos mais fortes, magia compensa, menos Zenny", true
		case "enemy_ai": return "IA dos inimigos", "Esperteza: alvos, curas, elementos, melhorias", true
		case "ai_by_strength": return "Por força", "Inimigos fortes pensam mais, até a IA escolhida", true
		case "ai_moods": return "Humores", "Personalidades reagem ao rumo da luta", true
		case "repeat": return "Repetir (R2)", "R2 no menu de comandos repete a magia ou habilidade da rodada anterior", true
		case "skip_seen": return "Pular já vistas", "Acelera cinemáticas de habilidade já vistas", true
		}
	case "move":
		switch key {
		case "instant_start": return "Partida rápida", "Anda já no primeiro quadro segurado", true
		case "stick": return "Analógico", "O analógico esquerdo anda no ângulo exato", true
		case "run_tilt": return "Inclinação p/ correr", "Inclinação que corre; menos que isso anda", true
		}
	case "disc":
		switch key {
		case "instant_loading": return "Carga rápida", "Pula cargas feitas sobre uma tela parada", true
		case "skip_black": return "Pular tela preta", "Velocidade total com a tela preta", true
		}
	case "minigame":
		switch key {
		case "speed": return "Minijogos", "Pesca, caça aos Sandfliers e Kecak", true
		}
	case "save":
		switch key {
		case "anywhere": return "Salvar em qualquer", "Salvar do acampamento funciona em todo lugar", true
		case "autosave": return "Salvar auto", "Salva a cada mapa novo, no cartão 2", true
		case "autosave_slot": return "Slot automático", "Número do save que o salvar auto usa no cartão 2", true
		}
	case "masters":
		switch key {
		case "tracker": return "Mestres", "Comando Mestres no menu do acampamento", true
		case "alerts": return "Aviso de Mestres", "Aviso quando um Mestre pode ensinar", true
		}
	case "assets":
		switch key {
		case "load": return "Carregar upscales", "Desenha as texturas em upscale/carregar/ no lugar das originais (GPU)", true
		case "dump": return "Gravar texturas", "Grava as texturas desenhadas em upscale/texturas/ para upscale", true
		}
	case "ui":
		switch key {
		case "language": return "Idioma", "Idioma do Painel e dos avisos do port", true
		}
	case "audio":
		switch key {
		case "positional": return "Som posicional", "Os efeitos sonoros pendem para o lado da tela de onde vêm e diminuem com a distância", true
		case "surround": return "Som surround 5.1", "Distribui o estéreo em 5.1: centro, subwoofer e ambiente atrás", true
		case "pc_music": return "Música em alta qualidade", "Trilha em alta qualidade da versão de PC da GOG, no lugar da do PS1 (pc_dir no bof4.ini indica a pasta)", true
		case "music_volume": return "Volume da música", "Volume da trilha em alta qualidade", true
		case "latency_ms": return "Latência", "Menor responde antes; aumente se chiar", true
		}
	case "turbo":
		switch key {
		case "speed": return "Turbo", "Velocidade enquanto F ou R3 está pressionado (ou ligado)", true
		case "toggle": return "Turbo alternado", "F ou R3 liga e desliga o turbo em vez de segurar", true
		}
	case "window":
		switch key {
		case "light_sprites": return "Luz nos sprites", "Os personagens pegam a cor e a luz do chão ao redor", true
		case "lighting": return "Iluminação", "Luz na cena pela forma dela: lados claros e sombreados (GPU)", true
		case "point_lights": return "Luzes automáticas", "Tochas, fogueiras e magias iluminam as paredes e os personagens perto delas (requer Iluminação, GPU)", true
		case "sprite_rim": return "Contorno nos sprites", "Uma borda clara fina no lado iluminado dos personagens (GPU)", true
		case "sprite_relief": return "Relevo nos sprites", "Volume suave nos personagens, estimado da própria arte, iluminado pelo sol e pelas luzes (GPU)", true
		case "sprite_shadows": return "Sombras dos personagens", "Os personagens projetam uma sombra suave no chão, longe da luz (GPU)", true
		case "sun_occlusion": return "Sombra do sol bloqueado", "Debaixo de um telhado, arco ou parede, os personagens perdem a luz e a sombra do sol (GPU)", true
		case "scenery_shadows": return "Sombra do cenário", "Poste, telhado e caixa passam a projetar a própria sombra no chão, e a mancha oval que o jogo pintava embaixo deles sai (GPU)", true
		case "torch_shadows": return "Sombras das tochas", "Perto de uma tocha ou fogueira, os personagens projetam uma segunda sombra, oposta a ela (GPU)", true
		case "blob_shadow": return "Sombra original", "A sombra redonda do jogo sob os personagens com Sombras dos personagens ligada (0% a esconde; GPU)", true
		case "pixel_art": return "Pixel art", "Arredonda as diagonais da pixel art ao ampliar (GPU)", true
		case "colorblind": return "Daltonismo", "Corrige as cores para protanopia, deuteranopia ou tritanopia", true
		case "reduce_flashes": return "Reduzir flashes", "Atenua os clarões de tela cheia de magias e eventos", true
		case "tilt_shift": return "Profundidade de campo", "Desfoca o alto e o baixo da cena, como numa maquete (campo e batalha; não afeta menus e texto)", true
		case "scene_glow": return "Brilho da cena", "Luz suave ao redor das partes claras", true
		case "contact_shadows": return "Sombra de contato", "Escurece de leve onde as paredes encontram o chão e ao pé das coisas (campo e batalha; GPU)", true
		case "god_rays": return "Raios de luz", "Feixes de sol descendo do céu, inclinados conforme o sol e barrados pelo que estiver no caminho (campo e batalha; GPU)", true
		case "glow_rays": return "Brilho radiante", "Feixes suaves de luz saindo das partes claras da cena, do lado do sol (campo e batalha; GPU)", true
		case "canopy_shadows": return "Sombra das árvores", "Sombras recortadas das copas balançando no chão, nas florestas (campo; GPU)", true
		case "water_reflections": return "Reflexo na água", "O cenário espelhado na água, ondulando, nos mapas com água (campo; GPU)", true
		case "falling_leaves": return "Folhas caindo", "Folhas rodando e caindo com o vento, nas florestas (campo; GPU)", true
		case "cloud_shadows": return "Sombra de nuvens", "Sombras de nuvens passando devagar pelo chão, em mapas a céu aberto; os raios de luz aparecem entre elas (campo e batalha; GPU)", true
		case "heat_haze": return "Tremor de calor", "O ar ondula de leve, mais ao fundo (campo e batalha; GPU)", true
		case "dust_motes": return "Partículas", "Pontos de luz flutuando (campo e batalha; GPU)", true
		case "anti_alias": return "Antisserrilhado", "Suaviza bordas serrilhadas (FXAA)", true
		case "scanlines": return "Linhas de TV", "Linhas escuras de TV de tubo (CRT)", true
		case "rim_soft": return "Contorno suave", "O contorno clareia a cor de baixo (luz suave) em vez de pintar de branco (GPU)", true
		case "sub_nclip": return "Fechar frestas finas", "Triângulos finos que o jogo descarta pelo arredondamento ao pixel são mantidos (frestas em alta resolução); muda um pouco o descarte do jogo", true
		case "crt_selective": return "CRT só no 2D", "Scanlines e máscara só nos personagens, menus e texto, não no cenário 3D (GPU)", true
		case "crt_mask": return "Máscara CRT", "Colunas vermelha, verde e azul de TV de tubo", true
		case "brightness": return "Brilho", "Brilho da imagem", true
		case "contrast": return "Contraste", "Contraste da imagem", true
		case "saturation": return "Saturação", "Intensidade das cores", true
		case "temperature": return "Temperatura", "Mais fria (azulada) ou mais quente (amarelada)", true
		case "sharpen": return "Nitidez", "Realça as bordas (FidelityFX CAS) antes de ampliar para a janela", true
		case "aspect": return "Proporção", "Formato da tela: a imagem do jogo fica centralizada", true
		case "widescreen": return "Widescreen", "Amplia a visão 3D para a proporção (experimental: o 2D estica)", true
		case "upscale_tone": return "Tom do upscale", "Mantém a textura ampliada no tom da arte que ela substitui, para não encostar na arte do jogo como uma mancha mais clara", true
		case "arena_ground": return "Chão inteiro da arena", "Em widescreen, o chão da batalha além do palco segue com a terra do palco, no lugar do preenchimento liso do jogo", true
		case "size": return "Tamanho da janela", "Tamanho da janela fora da tela cheia", true
		case "fps_counter": return "Contador de FPS", "Quadros desenhados por segundo, no canto superior direito da janela", true
		case "depth_of_field": return "Foco no líder", "Suaviza o que fica longe do líder", true
		case "color_grade": return "Cor da cena", "Colore cada cidade conforme sua luz", true
		case "vignette": return "Vinheta", "Escurece os cantos do campo", true
		case "fullscreen": return "Tela cheia", "Preenche a tela (F11 também alterna)", true
		case "scale": return "Escala", "Ajustar, ou múltiplos inteiros de 640x480", true
		case "detail": return "Escala de resolução", "Desenha a cena em 1, 2, 4, 6, 8 ou 9x a resolução (6x, 1920x1440, para 1440p; 9x, 2880x2160, para 4K; 8x e 9x pedem cerca de 1,6 e 2 GB de memória de vídeo)", true
		case "filter": return "Filtro", "Pixels nítidos, ou suavizados", true
		case "pause_unfocused": return "Pausa automática", "Pausa quando outra janela está ativa", true
		case "smooth_motion": return "60 fps", "Desenha quadros intermediários: movimento a 60 fps", true
		case "hardware": return "Desenho na GPU", "Desenha na placa de vídeo: mais suave", true
		case "smooth_effects": return "Efeitos suaves", "Suaviza texturas de efeitos translúcidos", true
		case "smooth_textures": return "Texturas suaves", "Suaviza as bordas das texturas do mundo e pessoas", true
		case "bloom_effects": return "Brilho dos efeitos", "Luz ao redor de efeitos brilhantes", true
		}
	case "text":
		switch key {
		case "font_scale": return "Tamanho do texto", "Tamanho dos textos em TrueType (com Fonte TrueType ligada)", true
		case "ttf": return "Fonte TrueType", "Textos do jogo numa fonte TrueType ([text] font)", true
		case "game_language": return "Idioma do jogo", "Idioma dos textos do jogo (translations/ do extract.py)", true
		case "scene_skip": return "Pular cenas", "Segure Start numa cena para acelerá-la até o fim", true
		case "subtitles": return "Legendas", "Falas em inglês no filme de abertura", true
		case "descriptions": return "Texto dos itens", "Descrições mostram efeitos ocultos do equipamento", true
		case "instant": return "Instantâneo", "Mostra cada página da mensagem de uma vez", true
		case "hold_to_advance": return "Segurar p/ avançar", "Segurar confirmar passa as páginas", true
		}
	case "camera":
		switch key {
		case "rotate_speed": return "Giro", "Velocidade do giro da câmera com L1/R1", true
		case "hold_to_spin": return "Girar contínuo", "Continua girando enquanto L1/R1 estiver preso", true
		case "stick": return "Analógico dir.", "O analógico direito gira a câmera", true
		case "stick_speed": return "Veloc. analógico", "Graus por segundo com o analógico no máximo", true
		case "stick_all_maps": return "Todos os mapas", "Giro livre também em mapas de ângulo fixo", true
		case "mouse": return "Mouse", "Arrastar com o botão direito gira a câmera", true
		case "mouse_speed": return "Veloc. do mouse", "Graus por pixel arrastado", true
		case "screen_shake": return "Tremor", "Tremor da câmera em ataques e eventos", true
		case "third_person": return "Câmera 3ª pessoa", "Câmera segue atrás do líder no campo", true
		}
	case "mouse":
		switch key {
		case "menus": return "Mouse nos menus", "O ponteiro escolhe as linhas dos menus", true
		}
	}
	return "", "", false
}

// The value text in Portuguese, for the fixed words option_text returns.
@(private)
painel_pt_value :: proc(text: string) -> string {
	switch text {
	case "On": return "Ligado"
	case "Off": return "Desligado"
	case "Fit": return "Ajustar"
	case "Integer": return "Inteira"
	case "Sharp": return "Nítido"
	case "Smooth": return "Suave"
	case "Original": return "Original"
	case "Aware": return "Atento"
	case "Smart": return "Esperto"
	case "Clever": return "Astuto"
	case "Tactical": return "Tático"
	case "Cunning": return "Ardiloso"
	case "Ruthless": return "Implacável"
	case "Mastermind": return "Mente mestra"
	case "Inn": return "Pousada"
	case "Camp": return "Acampamento"
	case "Protanopia": return "Protanopia"
	case "Sprites & 2D": return "Sprites e 2D"
	case "Everything": return "Tudo"
	case "Deuteranopia": return "Deuteranopia"
	case "Tritanopia": return "Tritanopia"
	}
	return text
}
