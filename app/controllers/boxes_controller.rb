class BoxesController < ApplicationController
  before_action :set_box, only: %i[show edit update destroy toggle_empty restore]

  def index
    # includes : la vue lit box.category pour chaque carte (N+1 sinon).
    base_scope = policy_scope(Box).not_draft.includes(:category)
    base_scope = base_scope.where(category_id: params[:category_id]) if params[:category_id].present?
    if params[:q].present?
      num = params[:q].to_s.gsub(/\D/, '')
      @boxes = num.present? ? base_scope.where(id: num) : base_scope.none
      if @boxes.one?
        b = @boxes.first
        @active_filter = if b.suppr? then "suppr"
                         elsif b.empty? then "empty"
                         end
      end
    elsif params[:filter] == "suppr"
      @boxes = base_scope.suppr.order(created_at: :desc)
    elsif params[:filter] == "empty"
      @boxes = base_scope.empty.order(created_at: :desc)
    else
      @boxes = base_scope.active.order(created_at: :desc)
    end
    @boxes = paginate(@boxes) unless params[:q].present?
    # Jauge des cartes : jouets sortis de chaque caisse affichée, en une requête.
    @toys_out = Toy.not_draft.where(box_id: @boxes.map(&:id)).group(:box_id).count
    own = if current_user.lead?
            Box
          else
            Box.where(id: Action.where(actionable_type: "Box",
                                       user: current_user).select(:actionable_id))
          end
    @count_scope = params[:category_id].present? ? own.where(category_id: params[:category_id]) : own
    @categories = Category.selectable.order(:name)
    @drafts = own.draft.order(:id)
  end

  def show
    authorize @box
    # Une caisse en brouillon n'a pas de fiche : son créateur reprend la création.
    if @box.draft?
      return redirect_to(policy(@box).update? ? edit_box_path(@box, new: true) : boxes_path)
    end

    # Tout le monde voit toutes les caisses, mais un employé ne voit que les
    # jouets qu'il a créés dedans (l'admin voit tout) — idem pour la timeline.
    # includes/with_attached_photo : la vue lit la catégorie et la photo de chaque carte (N+1 sinon).
    @toys = policy_scope(@box.toys).not_draft.includes(:quality_checks, :category).with_attached_photo
                                   .order(created_at: :desc).load
    @drafts = current_user.at?(:cq, :prix) ? Toy.none : policy_scope(@box.toys).draft.order(:id)
    # Jauge « jouets sortis / jouets annoncés » : tous les jouets sortis de la caisse, par
    # n'importe qui et quelle que soit leur destination (un employé ne voit que les siens en liste).
    @toys_out = @box.toys.not_draft.count
    @timeline = Action.where(actionable: @box)
                      .or(Action.where(actionable: @toys))
                      .includes(:user)
                      .order(created_at: :desc)
  end

  def new
    @box = Box.new
    authorize @box
  end

  def create
    @box = Box.new(box_params)
    # Création en deux étapes : brouillon jusqu'à l'enregistrement de l'étape 2 (cf. Draftable).
    @box.status = :draft if params[:new_flow]
    authorize @box
    if category_open? && @box.save
      Action.create!(user: current_user, actionable: @box,
                     content: "#{current_user.email} a créé la caisse C#{@box.id}")
      if params[:new_flow]
        redirect_to edit_box_path(@box, new: true), status: :see_other
      else
        redirect_to box_path(@box)
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    authorize @box
  end

  def update
    authorize @box
    creating = @box.draft?
    @box.assign_attributes(box_params)
    # À la création, la caisse n'est enregistrée que si le TRI a coché ses neuf vérifications
    # (exigence suspendue provisoirement : voir Box::TRI_CHECKS_REQUIRED).
    if creating && Box::TRI_CHECKS_REQUIRED && !@box.tri_checked?
      @box.errors.add(:base, "Cochez toutes les vérifications du tri avant d'enregistrer la caisse.")
      params[:new] = "true"
      return render :edit, status: :unprocessable_entity
    end

    @box.status = :pending if creating
    return render :edit, status: :unprocessable_entity unless category_open? && @box.save

    Action.create!(user: current_user, actionable: @box,
                   content: "#{current_user.email} a modifié la caisse C#{@box.id}")
    redirect_to box_path(@box), status: :see_other
  end

  def destroy
    authorize @box
    # Brouillon (flèche retour de l'étape 2, ou poubelle « à terminer ») : suppression définitive.
    if @box.draft?
      @box.discard_draft!
      return redirect_to boxes_path, status: :see_other
    end
    if @box.toys.where.not(status: %i[suppr draft]).any?
      redirect_to box_path(@box), alert: "Impossible de supprimer une caisse qui contient encore des jouets."
      return
    end
    if @box.update(status: :suppr)
      @box.toys.draft.find_each(&:discard_draft!)
      Action.create!(
        user: current_user,
        actionable: @box,
        content: "#{current_user.email} a supprimé la caisse C#{@box.id}"
      )
      redirect_to boxes_path, notice: "Caisse supprimée."
    else
      redirect_to box_path(@box), alert: @box.errors.full_messages.to_sentence
    end
  end

  def restore
    authorize @box
    if @box.update(status: :pending)
      Action.create!(user: current_user, actionable: @box,
                     content: "#{current_user.email} a remis la caisse C#{@box.id} en cours")
      redirect_to box_path(@box), notice: "Caisse C#{@box.id} remise en cours."
    else
      redirect_to box_path(@box), alert: @box.errors.full_messages.to_sentence
    end
  end

  def toggle_empty
    authorize @box
    return redirect_to box_path(@box), alert: "Impossible : la caisse C#{@box.id} est supprimée." if @box.suppr?

    new_status = @box.empty? ? :pending : :empty
    @box.update(status: new_status)
    label = new_status == :empty ? "marqué la caisse C#{@box.id} comme vide" : "marqué la caisse C#{@box.id} comme non vide"
    Action.create!(user: current_user, actionable: @box, content: "#{current_user.email} a #{label}")
    redirect_to box_path(@box), notice: new_status == :empty ? "✅ La caisse C#{@box.id} est bien vidée !" : nil
  end

  private

  def set_box
    @box = Box.find(params[:id])
  end

  # Blocage par catégorie au TRI : on ne crée une caisse que pour une catégorie cochée
  # dans sa matrice de compétences.
  def category_open?
    return true unless @box.category_id_changed? && @box.category
    return true if current_user.open_category?(@box.category, "tri")

    @box.errors.add(:category, "ne vous est pas ouverte")
    false
  end

  def box_params
    # :status volontairement exclu — le cycle de vie passe par toggle_empty/destroy/restore.
    permitted = params.require(:box).permit(:category_id, :nb_toys, tri_checks: [])
    permitted[:tri_checks] = Array(permitted[:tri_checks]).compact_blank if permitted.key?(:tri_checks)
    permitted
  end
end
