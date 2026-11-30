class ToysController < ApplicationController
  before_action :set_toy, only: %i[show edit update destroy verify confirm_verify restore toggle_sold refresh_price]
  before_action :box_find, only: %i[new create quick_discard]
  helper_method :new_flow?

  # SYSTEM_PROMPT = "Tu es un expert en vente de jouet d'occasion reconditionnés issus de dons.
  #   Je travaille pour une entreprise Française, dans la zone euros, qui vend des jouets d'occasion et je souhaiterais
  #   savoir à quel prix je peux les vendre en tenant compte du prix du neuf et des prix pratiqués par la concurrence.
  #   Peux-tu m'aider à trouver le prix de vente de ce jouet d'occasion en te basant obligatoirement sur
  #   l'état decrit ci-apres: Le jouet est #{system_prompt}.
  #   Merci de me faire une réponse en chiffres uniquement et sans lettres ni unité d'argent avec la valeur
  #   moyenne seulement. Par exemple : 10"

  def index
    # includes/with_attached_photo : la vue lit toy.category et toy.photo pour
    # chaque carte — sans préchargement c'est 3 requêtes par jouet (N+1).
    base_scope = policy_scope(Toy).not_draft.includes(:category).with_attached_photo
    base_scope = base_scope.where(category_id: params[:category_id]) if params[:category_id].present?
    if params[:q].present?
      num = params[:q].to_s.gsub(/\D/, '')
      @toys = num.present? ? base_scope.where(id: num) : base_scope.none
      if @toys.one?
        t = @toys.first
        @active_filter = if t.suppr? then "deleted"
                         elsif t.market? && t.sold? then "sold"
                         elsif t.market? then "validated"
                         end
      end
    elsif params[:filter] == "validated"
      @toys = base_scope.validated.available.order(created_at: :desc)
    elsif params[:filter] == "sold"
      @toys = base_scope.validated.sold.order(created_at: :desc)
    elsif params[:filter] == "deleted"
      @toys = base_scope.deleted.order(created_at: :desc)
    else
      @toys = base_scope.waiting.order(
        Arel.sql("CASE WHEN toys.status = 'review' THEN 0 ELSE 1 END"),
        created_at: :desc
      )
    end
    own = if current_user.admin?
            Toy
          else
            Toy.where(id: Action.where(actionable_type: "Toy",
                                       user: current_user).select(:actionable_id))
          end
    @count_scope = params[:category_id].present? ? own.where(category_id: params[:category_id]) : own
    @categories = Category.for_toys.order(:name)
    @drafts = policy_scope(Toy).draft.order(:id)
    @missing_price_count = current_user.admin? ? Toy.waiting.where(price: nil).joins(:photo_attachment).count : 0
    session.delete(:price_refresh_total) # ancien format
    refresh = session[:price_refresh]
    return unless current_user.admin? && refresh.present?

    @price_refresh_total = refresh["total"].to_i
    if @missing_price_count.zero?
      session.delete(:price_refresh)
      flash.now[:notice] = "Prix recalculé pour #{@price_refresh_total} jouet(s) !"
      @price_refresh_total = nil
    elsif refresh["started_at"].to_i < 30.minutes.ago.to_i
      # calcul manifestement abandonné (jobs en échec) : on rend la main
      session.delete(:price_refresh)
      @price_refresh_total = nil
    end
  end

  def show
    authorize @toy
    # Un brouillon n'a pas de fiche : on reprend sa création là où elle s'est arrêtée.
    return redirect_to edit_toy_path(@toy, new: true) if @toy.draft?

    @timeline = Action.where(actionable: @toy).includes(:user).order(created_at: :desc)
  end

  def quick_discard
    c = params[:toy] || {}
    @toy = Toy.new(
      box: @box, category: @box.toy_category, status: :suppr,
      french: c[:french].to_s == "1",
      ce_mark: c[:ce_mark].to_s == "1",
      safe: c[:safe].to_s == "1",
      clean: c[:clean].to_s == "1",
      complete: c[:complete].to_s == "1",
      playable: c[:playable].to_s == "1",
      operator_note: c[:operator_note].presence
    )
    authorize @toy
    @toy.save(validate: false)
    Action.create!(user: current_user, actionable: @toy,
                   content: "#{current_user.email} a jeté directement le jouet J#{@toy.id}")
    {
      french: "NC:français",
      ce_mark: "NC:CE/marque",
      safe: "NC:sécurité",
      clean: "NC:propreté",
      complete: "NC:complet",
      playable: "NC:jouable"
    }.each do |field, nc_key|
      unless @toy.send(field)
        Action.create!(user: current_user, actionable: @toy,
                       content: "[#{nc_key}] #{current_user.email} a rejeté #{nc_key.sub('NC:', '')} du jouet J#{@toy.id}")
      end
    end
    redirect_to box_path(@box), notice: "Jouet jeté.", status: :see_other
  end

  def new
    # Brouillon : le numéro J est réservé tout de suite, la fiche ne devient un vrai
    # jouet « en attente » qu'au premier enregistrement du formulaire (cf. Draftable).
    @toy = Toy.new(box: @box, category: @box.toy_category, status: :draft)
    authorize @toy
    @toy.save(validate: false)
    Action.create!(user: current_user, actionable: @toy,
                   content: "#{current_user.email} a débuté la création du jouet J#{@toy.id}")
    redirect_to edit_toy_path(@toy, new: true), status: :see_other
  end

  def create
    @toy = Toy.new(toy_params)
    authorize @toy
    authorize @box
    @toy.box = @box

    if @toy.save
      PriceiaJob.perform_later(@toy.id, french: @toy.french, ce_mark: @toy.ce_mark, safe: @toy.safe, clean: @toy.clean,
                                        complete: @toy.complete, playable: @toy.playable)
      Action.create!(user: current_user, actionable: @toy, content: "#{current_user.email} a créé le jouet J#{@toy.id}")
      redirect_to box_path(@box), notice: "Jouet créé avec succès.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @box = @toy.box
    authorize @toy
  end

  def update
    authorize @toy
    was_draft = @toy.draft?
    @toy.status = :pending if was_draft
    if @toy.update(toy_params.merge(price: nil))
      PriceiaJob.perform_later(@toy.id, french: @toy.french, ce_mark: @toy.ce_mark, safe: @toy.safe, clean: @toy.clean,
                                        complete: @toy.complete, playable: @toy.playable)
      Action.create!(user: current_user, actionable: @toy,
                     content: "#{current_user.email} a modifié le jouet J#{@toy.id}")
      if params[:from_new] == "1"
        redirect_to toy_path(@toy, back_box: @toy.box_id), notice: "Jouet créé avec succès.", status: :see_other
      else
        redirect_to toy_path(@toy), status: :see_other, notice: "modifié avec succès"
      end
    else
      @toy.status = :draft if was_draft
      @box = @toy.box
      @kept_photo = keep_uploaded_photo
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    authorize @toy
    # Brouillon (flèche retour du formulaire de création, ou poubelle « à terminer ») :
    # suppression définitive, sans passer par la corbeille.
    if @toy.draft?
      box = @toy.box
      @toy.discard_draft!
      return redirect_to box_path(box), status: :see_other
    end

    if @toy.update(status: :suppr)
      Action.create!(user: current_user, actionable: @toy,
                     content: "#{current_user.email} a supprimé le jouet J#{@toy.id}")
      redirect_to toys_path(filter: "deleted"), notice: "Jouet J#{@toy.id} supprimé."
    else
      redirect_to toy_path(@toy), alert: @toy.errors.full_messages.to_sentence
    end
  end

  def restore
    authorize @toy
    if @toy.update(status: :pending)
      Action.create!(user: current_user, actionable: @toy,
                     content: "#{current_user.email} a réintégré le jouet J#{@toy.id} en attente")
      redirect_to toys_path, notice: "Jouet J#{@toy.id} remis en attente."
    else
      redirect_to toy_path(@toy), alert: @toy.errors.full_messages.to_sentence
    end
  end

  def toggle_sold
    authorize @toy
    @toy.update!(sold: !@toy.sold)
    label = @toy.sold? ? "marqué le jouet J#{@toy.id} comme vendu" : "marqué le jouet J#{@toy.id} comme disponible"
    Action.create!(user: current_user, actionable: @toy, content: "#{current_user.email} a #{label}")
    redirect_to toy_path(@toy), notice: @toy.sold? ? "Jouet J#{@toy.id} marqué comme vendu." : nil
  end

  def refresh_price
    authorize @toy
    return redirect_to toy_path(@toy), alert: "Impossible de calculer le prix : le jouet n'a pas de photo." unless @toy.photo.attached?

    @toy.update(price: nil)
    PriceiaJob.perform_later(@toy.id, french: @toy.french, ce_mark: @toy.ce_mark, safe: @toy.safe, clean: @toy.clean,
                                      complete: @toy.complete, playable: @toy.playable)
    Action.create!(user: current_user, actionable: @toy,
                   content: "#{current_user.email} a relancé le calcul du prix du jouet J#{@toy.id}")
    redirect_to toy_path(@toy), notice: "Nouveau calcul du prix en cours pour le jouet J#{@toy.id}…", status: :see_other
  end

  def refresh_missing_prices
    authorize Toy, :refresh_missing_prices?
    toys = Toy.waiting.where(price: nil).joins(:photo_attachment)
    session[:price_refresh] = { "total" => toys.count, "started_at" => Time.current.to_i }
    toys.find_each do |toy|
      PriceiaJob.perform_later(toy.id, french: toy.french, ce_mark: toy.ce_mark, safe: toy.safe, clean: toy.clean,
                                       complete: toy.complete, playable: toy.playable)
      Action.create!(user: current_user, actionable: toy,
                     content: "#{current_user.email} a relancé le calcul du prix du jouet J#{toy.id}")
    end
    redirect_to toys_path, status: :see_other
  end

  def refresh_prices_status
    authorize Toy, :refresh_prices_status?
    render json: { remaining: Toy.waiting.where(price: nil).joins(:photo_attachment).count }
  end

  def cancel_price_refresh
    authorize Toy, :cancel_price_refresh?
    cancelled = 0
    SolidQueue::Job.where(class_name: "PriceiaJob", finished_at: nil).find_each do |job|
      job.discard
      cancelled += 1
    rescue StandardError
      # job déjà pris par un worker : il terminera son calcul
    end
    session.delete(:price_refresh)
    redirect_to toys_path, notice: "Calcul des prix arrêté (#{cancelled} en attente annulé(s)).", status: :see_other
  end

  def purge_deleted
    authorize Toy, :purge_deleted?
    toys = Toy.deleted
    toys.each { |toy| Action.where(actionable: toy).destroy_all }
    toys.destroy_all
    redirect_to toys_path(filter: "deleted"), notice: "Tous les jouets supprimés ont été définitivement effacés."
  end

  def verify
    @box = @toy.box
    authorize @toy
  end

  def confirm_verify
    authorize @toy
    new_status = params[:status]

    if @toy.update(verify_params.merge(status: new_status))
      Action.create!(
        user: current_user,
        actionable: @toy,
        content: "#{current_user.email} a passé le jouet J#{@toy.id} en statut: #{new_status}"
      )
      log_nonconformities
      if new_status == "market"
        redirect_to toys_path, notice: "Mise en vente de l'objet"
      else
        redirect_to toys_path, status: :see_other, notice: "Statut mis à jour : #{new_status}"
      end
    else
      @box = @toy.box
      render :verify, status: :unprocessable_entity
    end
  end

  private

  # Vrai pendant la création d'un jouet (new → edit?new=true), y compris quand le
  # formulaire est réaffiché après une erreur : seul le champ caché from_new
  # revient alors, et sans lui la page basculait en « Modifier le jouet ».
  def new_flow?
    params[:new].present? || params[:from_new] == "1" || @toy&.draft?
  end

  def log_nonconformities
    bool_nc = {
      french: "NC:français",
      ce_mark: "NC:CE/marque",
      safe: "NC:sécurité",
      clean: "NC:propreté",
      complete: "NC:complet",
      playable: "NC:jouable"
    }
    if params[:status] == "review"
      # Revaloriser : tous les critères actuellement à false sont des motifs de NC
      bool_nc.each do |attr, nc_key|
        next if @toy.send(attr)

        Action.create!(user: current_user, actionable: @toy,
                       content: "[#{nc_key}] #{current_user.email} a renvoyé #{nc_key.sub('NC:', '')} du jouet J#{@toy.id}")
      end
    else
      # Mise en vente : on logue uniquement les critères corrigés (changés)
      bool_nc.merge(category_id: "NC:catégorie").each do |attr, nc_key|
        next unless @toy.saved_change_to_attribute?(attr)

        Action.create!(user: current_user, actionable: @toy,
                       content: "[#{nc_key}] #{current_user.email} a corrigé #{nc_key.sub('NC:', '')} du jouet J#{@toy.id}")
      end
    end
  end

  def box_find
    @box = Box.find(params[:box_id])
  end

  def set_toy
    @toy = Toy.find(params[:id])
  end

  # Enregistrement refusé (catégorie à choisir…) alors qu'une photo vient d'être prise :
  # Rails n'envoie le fichier au stockage qu'après un enregistrement réussi, et le
  # formulaire réaffiché plantait sur une photo sans adresse (Sentry, 17/11/2026).
  # On dépose donc la photo tout de suite et le formulaire la renvoie par son
  # identifiant signé (champ caché) : l'opérateur n'a pas à la reprendre.
  def keep_uploaded_photo
    upload = params.dig(:toy, :photo)
    return upload.presence if upload.is_a?(String) # déjà déposée lors d'un refus précédent
    return unless upload.respond_to?(:original_filename)

    upload.rewind
    blob = ActiveStorage::Blob.create_and_upload!(io: upload, filename: upload.original_filename,
                                                  content_type: upload.content_type)
    @toy.photo = blob
    blob.signed_id
  end

  def toy_params
    # :status volontairement exclu — le cycle de vie (pending/market/suppr/review)
    # ne passe que par les actions dédiées (verify, destroy…), jamais par le formulaire.
    permitted = params.require(:toy).permit(:category_id, :french, :ce_mark, :safe, :clean, :barcode, :complete,
                                            :playable, :photo, :location, :operator_note)
    current_user.admin? ? permitted.except(:operator_note) : permitted
  end

  def verify_params
    params.require(:toy).permit(:category_id, :french, :ce_mark, :safe, :clean, :barcode, :complete, :playable, :photo, :price, :location,
                                :status, :admin_comment)
  end
end
