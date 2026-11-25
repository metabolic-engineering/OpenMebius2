classdef ConsoleApplication < handle
    % CONSOLEAPPLICATION Interactive presentation over the public project API.
    properties (SetAccess = private)
        Project = []
        Seed (1,1) double = 42
    end
    properties (Access = private)
        IO
        TemplateRoot string
        NextAction (1,1) double = 1
    end
    methods
        function obj = ConsoleApplication(io, templateRoot)
            obj.IO = io;
            obj.TemplateRoot = templateRoot;
        end

        function project = run(obj, directory)
            obj.IO.write("OpenMebius2 対話式CUI — ? でヘルプ、:back で入力取消、:quit で保存終了");
            finished = false;
            while ~finished
                try
                    if directory ~= ""
                        pending = directory;
                        directory = "";
                        obj.open(pending);
                    end
                    if isempty(obj.Project)
                        finished = obj.start();
                    else
                        info = obj.Project.getProjectInfo();
                        obj.IO.write(newline + "プロジェクト: " + info.Name);
                        obj.IO.write("手順: 1 取込 → 2〜4 入力確認 → 5 MDV → 6 条件 → 7 実行 → 8 結果。9 でスクリプト出力。");
                        action = obj.IO.choose("操作を選択してください", [ ...
                            "実験データの取込"; "実験情報（増殖速度・OD）"; ...
                            "基質の取り込み速度"; "標識定義・トレーサー混合条件"; ...
                            "MDV計算・確認"; "計算条件の追加・編集"; ...
                            "計算実行"; "結果確認"; "再実行スクリプト出力"; ...
                            "現在の入力・バッチ一覧"], ...
                            Default = obj.NextAction, ZeroLabel = "保存して終了");
                        switch action
                            case 0
                                finished = true;
                            case 1
                                obj.importData();
                            case 2
                                obj.editInformation();
                            case 3
                                obj.editUptake();
                            case 4
                                obj.editLabeling();
                            case 5
                                obj.calculateMDV();
                            case 6
                                obj.configureBatch();
                            case 7
                                obj.runBatches();
                            case 8
                                obj.results();
                            case 9
                                obj.exportScript();
                            case 10
                                obj.showInputs();
                        end
                    end
                catch exception
                    switch string(exception.identifier)
                        case "OpenMebius2:CUI:Quit"
                            finished = true;
                        case "OpenMebius2:CUI:Back"
                            obj.IO.write("入力を取り消しました。");
                        otherwise
                            obj.IO.write("エラー [" + string(exception.identifier) + "]: " + string(exception.message));
                    end
                end
            end
            if ~isempty(obj.Project)
                obj.Project.save();
                obj.IO.write("保存しました: " + obj.Project.Paths.RootDirectory);
            end
            project = obj.Project;
        end
    end

    methods (Access = private)
        function done = start(obj)
            action = obj.IO.choose("プロジェクト", ["新規作成"; "既存プロジェクトを開く"], ZeroLabel = "終了");
            done = action == 0;
            if action == 2
                obj.open(obj.IO.path("プロジェクトのパス", ""));
            elseif action == 1
                folders = dir(obj.TemplateRoot);
                folders = folders([folders.isdir] & ~startsWith(string({folders.name}), '.'));
                paths = string(fullfile({folders.folder}, {folders.name}));
                paths = paths(isfile(fullfile(paths, 'metabolic_network.xlsx')));
                labels = strings(size(paths));
                for i = 1:numel(paths)
                    [~, labels(i)] = fileparts(paths(i));
                end
                selected = obj.IO.choose("モデルテンプレート", [labels(:); "パスを直接入力"]);
                obj.requireSelection(selected);
                if selected <= numel(paths)
                    template = paths(selected);
                else
                    template = obj.IO.path("モデルテンプレートのディレクトリ", "");
                end
                directory = obj.IO.path("新規プロジェクトの保存先（親フォルダーは既存）", "");
                [~, defaultName] = fileparts(directory);
                name = obj.IO.text("プロジェクト名", defaultName);
                author = obj.IO.text("作成者", "", "空欄でも構いません。", Required = false);
                organism = obj.IO.text("生物種", "", "空欄でも構いません。", Required = false);
                method = obj.correctionMethod();
                obj.Project = openmebius.api.ProjectClient.create(directory, ...
                    TemplateDirectory = template, Name = name, Author = author, ...
                    Organism = organism, MDVCorrectionMethod = method, ...
                    MessageReporter = @(message) obj.message(message));
                obj.IO.write("作成しました。次に実験ワークブックを取り込んでください。");
            end
        end

        function open(obj, directory)
            method = obj.correctionMethod();
            obj.Project = openmebius.api.ProjectClient.open(directory, ...
                MDVCorrectionMethod = method, MessageReporter = @(message) obj.message(message));
            if ~isempty(obj.Project.getResultIDs())
                obj.NextAction = 8;
            elseif ~isempty(obj.Project.getExperimentNames())
                obj.NextAction = 6;
            end
        end

        function method = correctionMethod(obj)
            methods = ["skew"; "matrix"; "least-squares"; "least-squares-with-fraction"];
            selected = obj.IO.choose("MDV自然同位体補正法（このセッションと再実行スクリプトで使用）", methods);
            obj.requireSelection(selected);
            method = methods(selected);
        end

        function importData(obj)
            path = obj.IO.path("実験XLSXファイルまたはディレクトリ", "");
            if isfolder(path)
                files = dir(fullfile(path, '*.xlsx'));
                files = files(~startsWith(string({files.name}), '~$'));
                if isempty(files)
                    error("OpenMebius2:CUI:NoWorkbooks", "XLSXファイルがありません。");
                end
                positions = obj.IO.select("取り込む実験", string({files.name}));
                paths = string(fullfile({files(positions).folder}, {files(positions).name}));
            else
                paths = path;
            end
            report = obj.Project.importExperiments(paths);
            obj.IO.write("取込: " + numel(report.ImportedFiles) + " 件 / 既存のためスキップ: " + numel(report.SkippedFiles) + " 件");
            obj.NextAction = 2;
        end

        function name = experiment(obj)
            names = obj.Project.getExperimentNames();
            if isempty(names)
                error("OpenMebius2:CUI:NoExperiments", "先に実験データを取り込んでください。");
            end
            selected = obj.IO.choose("実験を選択", names);
            obj.requireSelection(selected);
            name = names(selected);
        end

        function editInformation(obj)
            name = obj.experiment();
            tables = obj.Project.getExperimentTables();
            info = tables.Information(name,:);
            obj.IO.write(info);
            mu = obj.IO.number("増殖速度 mu (h^-1、正数)", info.mu, Min = 0, StrictMin = true);
            odi = obj.IO.number("初期OD ODi (0以上)", info.ODi, Min = 0);
            odf = obj.IO.number("最終OD ODf (ODiより大きい値)", info.ODf, Min = odi, StrictMin = true);
            if obj.IO.confirm("実験情報を保存してMDVを再計算しますか", true)
                obj.Project.setExperimentInfo(name, Mu = mu, ODi = odi, ODf = odf);
                obj.IO.write("実験情報と再計算したMDVを保存しました。");
                obj.NextAction = 3;
            end
        end

        function editUptake(obj)
            name = obj.experiment();
            tables = obj.Project.getExperimentTables();
            obj.IO.write(tables.Uptake(name,:));
            names = string(tables.Uptake.Properties.VariableNames);
            selected = obj.IO.choose("基質・交換代謝物を選択", names);
            obj.requireSelection(selected);
            value = obj.IO.number("取り込み速度（モデルと同じ符号・単位、通常 mmol/gDCW/h）", ...
                tables.Uptake{name, names(selected)});
            if obj.IO.confirm("取り込み速度を保存しますか", true)
                obj.Project.setUptake(name, names(selected), value);
                obj.NextAction = 4;
            end
        end

        function editLabeling(obj)
            selected = obj.IO.choose("標識条件", ["実験ごとのトレーサー混合比"; "標識定義・純度の追加／更新"]);
            obj.requireSelection(selected);
            if selected == 2
                obj.defineLabel();
                return
            end
            name = obj.experiment();
            tables = obj.Project.getExperimentTables();
            obj.IO.write(tables.Tracer(name,:));
            substrates = string(tables.Tracer.Properties.VariableNames);
            selected = obj.IO.choose("標識基質を選択", substrates);
            obj.requireSelection(selected);
            substrate = substrates(selected);
            definitions = obj.Project.getLabelDefinitions(substrate);
            labels = unique(definitions.Name, 'stable');
            if isempty(labels)
                error("OpenMebius2:CUI:NoLabels", "対応する標識定義を先に追加してください。");
            end
            current = split(string(tables.Tracer{name, substrate}), ';');
            current = split(current, '~', 2);
            [known, previous] = ismember(current(:,1), labels);
            defaults = "1";
            if all(known)
                defaults = join(string(previous(:).'), ',');
            end
            selected = obj.IO.select("原子数が一致するトレーサー", labels, defaults);
            ratios = ones(numel(selected),1)/numel(selected);
            if all(known) && isequal(selected(:), previous(:)) && size(current,2) == 2
                ratios = str2double(current(:,2));
            end
            ratios = obj.IO.ratios(numel(selected), ratios);
            obj.IO.write(table(labels(selected), ratios(:), VariableNames = ["Tracer","Ratio"]));
            if obj.IO.confirm("混合条件を保存しますか", true)
                obj.Project.setTracer(name, substrate, labels(selected), ratios);
                obj.NextAction = 5;
            end
        end

        function defineLabel(obj)
            definitions = obj.Project.getLabelDefinitions();
            obj.IO.write(definitions);
            name = obj.IO.text("トレーサー名（同名は更新）", "");
            found = find(definitions.Name == name, 1);
            count = 6; patterns = "#100000,#000000"; ratios = [0.99;0.01];
            if ~isempty(found)
                count = definitions.AtomCount(found);
                patterns = join(definitions.Patterns{found}, ',');
                ratios = definitions.Ratios{found};
            end
            count = obj.IO.number("標識原子数", count, Min = 1, Integer = true);
            patterns = strip(split(obj.IO.text("標識パターン（# と0/1、カンマ区切り）", ...
                patterns, "例: 炭素6個の[1]Glcなら #100000,#000000"), ','));
            if numel(ratios) ~= numel(patterns)
                ratios = ones(numel(patterns),1)/numel(patterns);
            end
            ratios = obj.IO.ratios(numel(patterns), ratios);
            if obj.IO.confirm("標識定義を保存しますか", true)
                obj.Project.setLabelDefinition(name, count, patterns, ratios);
                obj.IO.write("定義を保存しました。混合条件からこのトレーサーを選択できます。");
            end
        end

        function calculateMDV(obj)
            report = obj.Project.calculateMDV();
            obj.IO.write("MDV計算・保存が完了しました。補正法: " + report.CorrectionMethod);
            for warning = report.Warnings(:).'
                obj.IO.write(warning);
            end
            name = obj.experiment();
            obj.IO.write(obj.Project.getMDVTable(name));
            obj.NextAction = 6;
        end

        function configureBatch(obj)
            names = obj.Project.getExperimentNames();
            if isempty(names)
                error("OpenMebius2:CUI:NoExperiments", "先に実験を取り込んでください。");
            end
            batches = obj.Project.getBatches();
            choice = 1;
            if ~isempty(batches)
                choice = obj.IO.choose("計算条件", ["新規バッチ"; batches.name + " [" + string({batches.config.status}).' + "]"]);
                obj.requireSelection(choice);
            end
            config = obj.Project.defaultBatchConfig();
            config.CIConf.grid.executionMode = 'serial';
            config.CIConf.grid.workerCount = min(4, config.CIConf.grid.workerCount);
            name = "baseline"; description = ""; defaultSelection = "all"; editID = "";
            if choice > 1
                row = choice - 1;
                config = batches.config(row);
                name = batches.name(row);
                description = batches.description(row);
                [~, selected] = ismember(string(batches.exp{row}), names);
                defaultSelection = join(string(selected), ',');
                if string(config.status) == "ready"
                    editID = batches.id(row);
                else
                    name = name + " repeat";
                    obj.IO.write("計算済みの結果を保管し、新しいバッチとして追加します。");
                end
            end
            name = obj.IO.text("バッチ名", name);
            description = obj.IO.text("説明", description, "任意の説明です。", Required = false);
            selection = obj.IO.select("使用する実験（複数選択は同時フィット）", names, defaultSelection);
            config.iteration = obj.IO.number("最適化の初期点数", config.iteration, Min = 1, Integer = true);
            config.initialFlux.maxTime = obj.IO.number("初期点探索のタイムアウト (秒)", config.initialFlux.maxTime, Min = 0, StrictMin = true);
            modes = ["serial"; "parallel"];
            selected = obj.IO.choose("最適化の実行方式（parallel は Parallel Computing Toolbox が必要）", ...
                modes, Default = find(modes == string(config.optimizationExecutionMode), 1));
            obj.requireSelection(selected);
            config.optimizationExecutionMode = char(modes(selected));
            if selected == 2
                config.CIConf.grid.workerCount = obj.IO.number("最大ワーカー数", ...
                    config.CIConf.grid.workerCount, Min = 1, Integer = true);
            end
            config.fluxLB = obj.IO.number("フラックス下限（FVA）", config.fluxLB);
            config.fluxUB = obj.IO.number("フラックス上限（FVA）", config.fluxUB, Min = config.fluxLB, StrictMin = true);
            config.fmincon.enforceFluxBounds = obj.IO.confirm("最適化でもフラックス上下限を強制しますか", logical(config.fmincon.enforceFluxBounds));
            config.fmincon.finiteDifferenceStepSizeSearch.enabled = ...
                obj.IO.confirm("有限差分ステップ幅の探索を行いますか", logical(config.fmincon.finiteDifferenceStepSizeSearch.enabled));
            config = obj.confidenceSettings(config);
            seed = obj.IO.number("実行全体の乱数シード", obj.Seed, Min = 0, Max = 2^32-1, Integer = true);
            obj.IO.write("バッチ: " + name + " / 実験: " + join(names(selection), ', ') + ...
                " / 初期点: " + config.iteration + " / " + string(config.optimizationExecutionMode) + " / seed: " + seed);
            if obj.IO.confirm("この計算条件を保存しますか", true)
                if editID == ""
                    obj.Project.addBatch(name, Experiments = names(selection), Config = config, Description = description);
                else
                    obj.Project.updateBatch(editID, name, Experiments = names(selection), Config = config, Description = description);
                end
                obj.Seed = seed;
                obj.NextAction = 7;
            end
        end

        function config = confidenceSettings(obj, config)
            defaultChoice = 1;
            if config.isCalcCI
                defaultChoice = 2 + (string(config.CIConf.algorithm) == "Grid search");
            end
            selected = obj.IO.choose("信頼区間", ["計算しない"; "Monte Carlo（並列実行）"; "Grid search"], Default = defaultChoice);
            obj.requireSelection(selected);
            config.isCalcCI = selected ~= 1;
            if selected == 2
                config.CIConf.algorithm = 'Monte Carlo';
                config.CIConf.MC.iteration = obj.IO.number("Monte Carlo試行数", config.CIConf.MC.iteration, Min = 1, Integer = true);
            elseif selected == 3
                config.CIConf.algorithm = 'Grid search';
                modes = ["serial"; "parallel"];
                mode = obj.IO.choose("Grid searchの実行方式", modes, ...
                    Default = find(modes == string(config.CIConf.grid.executionMode), 1));
                obj.requireSelection(mode);
                config.CIConf.grid.executionMode = char(modes(mode));
                if mode == 2
                    config.CIConf.grid.workerCount = obj.IO.number("最大ワーカー数", ...
                        config.CIConf.grid.workerCount, Min = 1, Integer = true);
                end
                while true
                    points = obj.IO.number("グリッド点数（正の偶数）", config.CIConf.grid.points, Min = 2, Integer = true);
                    if mod(points,2) == 0
                        break
                    end
                    obj.IO.write("偶数を入力してください。");
                end
                config.CIConf.grid.points = points;
                config.CIConf.grid.iteration = obj.IO.number("各点の最適化回数", config.CIConf.grid.iteration, Min = 1, Integer = true);
            end
        end

        function runBatches(obj)
            obj.IO.write(obj.Project.getBatches());
            report = obj.Project.validate();
            if ~report.IsValid
                obj.IO.write(join(report.Errors, newline));
                obj.NextAction = 5;
                return
            end
            if isempty(report.ReadyBatchIDs)
                obj.IO.write("計算待ちのバッチがありません。再計算する場合は計算条件から新規バッチを追加してください。");
                obj.NextAction = 6;
                return
            end
            obj.IO.write("計算待ち: " + numel(report.ReadyBatchIDs) + " 件 / seed: " + obj.Seed);
            if obj.IO.confirm("計算を開始しますか", false)
                obj.Project.run(Seed = obj.Seed, ProgressReporter = @(progress) obj.progress(progress));
                obj.IO.write("計算が完了しました。");
                obj.NextAction = 8;
            end
        end

        function results(obj)
            ids = obj.Project.getResultIDs();
            if isempty(ids)
                obj.IO.write("保存された結果はありません。");
                return
            end
            batches = obj.Project.getBatches();
            labels = ids;
            for i = 1:numel(ids)
                row = find(batches.id == ids(i),1);
                if ~isempty(row)
                    labels(i) = batches.name(row) + " / " + ids(i);
                end
            end
            selected = obj.IO.choose("結果を選択（保存時の条件による結果）", labels);
            obj.requireSelection(selected);
            data = obj.Project.getResult(ids(selected));
            obj.IO.write(compose('RSS = %.8g / chi-square threshold = %.8g', data.RSS, data.threshold));
            obj.IO.write(obj.Project.getFluxTable(ids(selected)));
            fit = obj.Project.getFitTable(ids(selected));
            obj.IO.write("MDV比較（先頭20行）");
            obj.IO.write(fit(1:min(20,height(fit)),:));
            if height(fit) > 20 && obj.IO.confirm("MDV比較表を全行表示しますか", false)
                obj.IO.write(fit);
            end
            obj.NextAction = 9;
        end

        function exportScript(obj)
            batches = obj.Project.getBatches();
            if isempty(batches)
                error("OpenMebius2:CUI:NoBatches", "先に計算条件を設定してください。");
            end
            selected = obj.IO.select("現在の入力で再実行するバッチ（計算済みも新規計算）", batches.name);
            file = obj.IO.path("出力するMATLABスクリプト (.m)", ...
                fullfile(obj.Project.Paths.RootDirectory, 'replay_analysis.m'));
            seed = obj.IO.number("再実行の乱数シード", obj.Seed, Min = 0, Max = 2^32-1, Integer = true);
            artifact = obj.Project.exportScript(file, BatchIDs = batches.id(selected), Seed = seed);
            obj.IO.write("スクリプト: " + artifact.ScriptFile);
            obj.IO.write("入力スナップショット: " + artifact.InputDirectory);
            obj.IO.write("両方を一緒に保管してください。スクリプトを実行するたびに新しいプロジェクトを作成します。");
            obj.Seed = seed;
            obj.NextAction = 0;
        end

        function showInputs(obj)
            tables = obj.Project.getExperimentTables();
            obj.IO.write(tables.Information);
            obj.IO.write(tables.Uptake);
            obj.IO.write(tables.Tracer);
            obj.IO.write(obj.Project.getBatches());
        end

        function message(obj, message)
            if ismember(message.Level, ["warning","error","fatal"])
                obj.IO.write("[" + message.Level + "] " + message.Text);
            end
        end

        function progress(obj, progress)
            obj.IO.write(progress.id + " " + progress.status + " " + compose('%.0f%%',100*progress.rate));
        end
    end

    methods (Static, Access = private)
        function requireSelection(value)
            if value == 0
                error("OpenMebius2:CUI:Back", "Form canceled.");
            end
        end
    end
end
