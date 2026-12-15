require "test_helper"

class PriceiaJobTest < ActiveJob::TestCase
  API_URL = URI("https://api.anthropic.com/v1/messages")

  # Faux client de l'API Claude : `messages.create` renvoie la réponse ou lève l'erreur donnée.
  class FakeClient
    attr_reader :requests

    def initialize(&reply)
      @reply = reply
      @requests = []
    end

    def messages = self

    def create(**params)
      @requests << params
      @reply.call
    end
  end

  Block = Struct.new(:type, :text)
  Message = Struct.new(:content, :stop_reason, :stop_details, :usage)
  Usage = Struct.new(:input_tokens, :output_tokens)

  def answer(text, thinking: false)
    blocks = [Block.new(:text, text)]
    blocks.unshift(Block.new(:thinking, nil)) if thinking
    FakeClient.new { Message.new(blocks, :end_turn, nil, Usage.new(2480, 210)) }
  end

  def refusing_api
    FakeClient.new do
      raise Anthropic::Errors::BadRequestError.new(url: API_URL, status: 400, headers: nil, body: nil, request: nil,
                                                   response: nil, message: "Could not process image")
    end
  end

  def overloaded_api
    FakeClient.new do
      raise Anthropic::Errors::InternalServerError.new(url: API_URL, status: 529, headers: nil, body: nil, request: nil,
                                                       response: nil, message: "Overloaded")
    end
  end

  setup do
    ActiveStorage::Current.url_options = { host: "localhost", port: 3000 } # le service Disk exige un hôte pour photo.url
    @toy = create_toy(admin_comment: "poupée ancienne")
    @toy.photo.attach(io: StringIO.new("fake"), filename: "jouet.jpg", content_type: "image/jpeg")
    # Les tests stockent les photos sur disque ; par défaut on simule la production (photo hébergée).
    @photo_by_url = PriceiaJob.method(:photo_by_url?)
    PriceiaJob.define_singleton_method(:photo_by_url?) { |_photo| true }
  end

  teardown { PriceiaJob.define_singleton_method(:photo_by_url?, @photo_by_url) }

  # Minitest 6 n'a plus minitest/mock : on redéfinit PriceiaJob.client le temps du test.
  def perform(client, **criteria)
    original = PriceiaJob.method(:client)
    PriceiaJob.define_singleton_method(:client) { client }
    PriceiaJob.perform_now(@toy.id, french: true, ce_mark: true, safe: true, clean: true, complete: true, playable: true,
                                    **criteria)
  ensure
    PriceiaJob.define_singleton_method(:client, original)
  end

  test "image refusée par le fournisseur : pas de nouvel essai, prix vide, fiche marquée « prix à saisir »" do
    perform(refusing_api)
    @toy.reload
    assert_nil @toy.price
    assert @toy.pricing_blocked?
    assert_match "poupée ancienne", @toy.admin_comment, "le commentaire existant est conservé"
    assert_match Toy::PRICING_BLOCKED_NOTE, @toy.admin_comment
    assert_no_enqueued_jobs only: PriceiaJob
  end

  test "le modèle refuse de répondre : même traitement qu'une image refusée" do
    perform(FakeClient.new { Message.new([], :refusal, nil) })
    assert @toy.reload.pricing_blocked?
    assert_no_enqueued_jobs only: PriceiaJob
  end

  test "réponse sans chiffre (« ce n'est pas un jouet ») : fiche marquée « prix à saisir », sortie des prix manquants" do
    assert_includes Toy.missing_price, @toy
    perform(answer("Je ne peux pas estimer le prix : l'objet est un stylo, pas un jouet."))
    @toy.reload
    assert_nil @toy.price
    assert @toy.pricing_blocked?
    assert_not_includes Toy.missing_price, @toy
    assert_no_enqueued_jobs only: PriceiaJob
  end

  test "le marquage ne se duplique pas si le job est relancé" do
    perform(refusing_api)
    perform(refusing_api)
    assert_equal 1, @toy.reload.admin_comment.scan(Toy::PRICING_BLOCKED_NOTE).size
  end

  test "jouet sans photo : aucun appel à l'API, fiche non marquée (Sentry, novembre 2026)" do
    @toy.photo.detach
    client = answer("12")
    perform(client)
    assert_empty client.requests
    assert_nil @toy.reload.price
    assert_not @toy.pricing_blocked?
  end

  test "un calcul réussi efface la note « prix IA impossible » et garde le reste du commentaire" do
    perform(refusing_api)
    assert @toy.reload.pricing_blocked?
    perform(answer("12"))
    assert_not @toy.reload.pricing_blocked?
    assert_equal "poupée ancienne", @toy.admin_comment
  end

  test "réponse normale : le prix est écrit, la photo et le modèle Haiku sont envoyés" do
    client = answer("12")
    perform(client)
    assert_equal 12, @toy.reload.price.to_i
    request = client.requests.first
    assert_equal "claude-haiku-5-5", request[:model]
    source = request[:messages].first[:content].first[:source]
    assert_equal "url", source[:type]
    assert_match %r{\Ahttp://localhost:3000/}, source[:url]
  end

  test "photo sur le disque local (développement) : le fichier est envoyé, pas un lien" do
    PriceiaJob.define_singleton_method(:photo_by_url?, @photo_by_url)
    ActiveStorage::Current.url_options = nil # comme dans un job : aucun hôte pour fabriquer un lien
    client = answer("7")
    perform(client)
    assert_equal 7, @toy.reload.price.to_i
    assert_equal({ type: "base64", media_type: "image/jpeg", data: Base64.strict_encode64("fake") },
                 client.requests.first[:messages].first[:content].first[:source])
  end

  test "photo hébergée (Cloudinary, production) : envoyée en lien, sans dépendre du service Disk" do
    PriceiaJob.define_singleton_method(:photo_by_url?, @photo_by_url)
    hosted = Struct.new(:service).new(Class.new { def self.name = "ActiveStorage::Service::CloudinaryService" }.new)
    assert PriceiaJob.photo_by_url?(hosted)
    # En production la constante DiskService n'est pas chargée : le code ne doit pas la nommer.
    code = Rails.root.join("app/jobs/priceia_job.rb").read.lines.reject { |line| line.strip.start_with?("#") }.join
    assert_no_match(/is_a\?\(ActiveStorage::Service::/, code)
  end

  test "chaque calcul est journalisé avec le prix, les critères en malus et le coût" do
    logs = capture_logs { perform(answer("5"), clean: false, complete: false) }
    assert_match "PriceiaJob : J#{@toy.id} → 5 € (sale, incomplet) — 2480 + 210 jetons, ≈0.00035 $", logs
  end

  test "jouet sans défaut : « parfait état » dans le log" do
    assert_match "(parfait état)", capture_logs { perform(answer("12")) }
  end

  test "le prompt signale le malus quand le jouet est incomplet" do
    client = answer("5")
    perform(client, complete: false)
    assert_match "malus fort : pièces manquantes", client.requests.first[:messages].first[:content].last[:text]
  end

  test "la réponse commence par un bloc de réflexion : seul le texte compte" do
    perform(answer("15 €", thinking: true))
    assert_equal 15, @toy.reload.price.to_i
  end

  test "API momentanément surchargée : le job est reprogrammé, la fiche n'est pas marquée" do
    perform(overloaded_api)
    @toy.reload
    assert_nil @toy.price
    assert_not @toy.pricing_blocked?
    assert_enqueued_jobs 1, only: PriceiaJob
  end

  private

  def capture_logs
    io = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    yield
    io.string
  ensure
    Rails.logger = original
  end
end
