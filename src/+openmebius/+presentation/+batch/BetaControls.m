classdef BetaControls
    % BETACONTROLS RunConfig settings for the BRACE search.
    % RunConfig.mlapp calls this class by the former name of the solver.
    methods (Static)
        function install(app)
            algorithm = app.AlgorithmDropDown;
            algorithm.Items = unique([algorithm.Items, ...
                {'BRACE','INST Fisher','INST Adjoint','INST Collocation'}], 'stable');
            algorithm.Tooltip = "BRACE (branch and bound with convex EMU relaxation) is " + ...
                "for steady state. Use INST Fisher for time courses, " + ...
                "INST Adjoint for many variables or INST Collocation for a simultaneous state and flux fit.";
            app.AlgorithmCIDropDown.Tooltip = ...
                "INST Fisher, INST Adjoint and INST Collocation support Grid search only. " + ...
                "BRACE supports Grid search and Monte Carlo.";
            grid = uigridlayout(app.GridLayout26, [7, 2], ...
                'ColumnWidth', {'1x', 94}, 'RowHeight', {22, 23, 23, 23, 23, 23, '1x'}, ...
                'Padding', [0 0 0 0], 'RowSpacing', 3, 'Visible', 'off');
            grid.Layout.Row = [4 5];
            grid.Layout.Column = 1;
            header = uilabel(grid, 'Text', 'Steady-state MFA  /  BRACE', 'FontWeight', 'bold');
            header.Layout.Row = 1;
            header.Layout.Column = [1 2];
            labels = ["Maximum nodes", "Time limit (s)", "Absolute RSS gap", "Relative RSS gap", "Verification nodes"];
            names = ["maxNodes", "maxSeconds", "absoluteGap", "relativeGap", "verificationNodes"];
            fields = struct;
            for i = 1:numel(names)
                label = uilabel(grid, 'Text', labels(i));
                label.Layout.Row = i + 1;
                label.Layout.Column = 1;
                field = uieditfield(grid, 'numeric', 'Limits', [0 Inf], ...
                    'Tag', "Brace_" + names(i), 'ValueDisplayFormat', '%.6g');
                field.Layout.Row = i + 1;
                field.Layout.Column = 2;
                if names(i) == "maxNodes"
                    field.Value = 255;
                    field.Limits = [1 Inf];
                    field.RoundFractionalValues = 'on';
                elseif names(i) == "verificationNodes"
                    field.RoundFractionalValues = 'on';
                    field.Tooltip = "Zero disables the independent outward-rounded verification pass.";
                elseif names(i) == "maxSeconds"
                    field.Value = 60;
                    field.LowerLimitInclusive = 'off';
                end
                fields.(names(i)) = field;
            end
            note = uilabel(grid, 'Text', ...
                "Steady state only. Grid search and Monte Carlo refit each " + ...
                "grid point or sample with one bounded search.", ...
                'WordWrap', 'on', 'VerticalAlignment', 'top');
            note.Layout.Row = 7;
            note.Layout.Column = [1 2];
            grid.UserData = fields;
            algorithm.UserData = struct('brace',grid,'inst', ...
                openmebius.presentation.batch.InstSolverControls.install(app));
            algorithm.ValueChangedFcn = @(~, ~) openmebius.presentation.batch.BetaControls.refresh(app);
        end

        function render(app, viewModel)
            fields = app.AlgorithmDropDown.UserData.brace.UserData;
            for name = string(fieldnames(fields))'
                fields.(name).Value = viewModel.Brace.(name);
            end
            app.AlgorithmDropDown.UserData.inst = openmebius.presentation.batch ...
                .InstSolverControls.render(app,app.AlgorithmDropDown.UserData.inst,viewModel);
            openmebius.presentation.batch.BetaControls.refresh(app);
        end

        function viewModel = collect(app, viewModel)
            fields = app.AlgorithmDropDown.UserData.brace.UserData;
            for name = string(fieldnames(fields))'
                viewModel.Brace.(name) = fields.(name).Value;
            end
            viewModel = openmebius.presentation.batch.InstSolverControls.collect( ...
                app.AlgorithmDropDown.UserData.inst,viewModel);
        end

        function refresh(app)
            brace = strcmp(app.AlgorithmDropDown.Value, 'BRACE');
            app.AlgorithmDropDown.UserData.brace.Visible = matlab.lang.OnOffSwitchState(brace);
            openmebius.presentation.batch.InstSolverControls.refresh( ...
                app,app.AlgorithmDropDown.UserData.inst,string(app.AlgorithmDropDown.Value));
            % Preserve generic settings when switching back and forth.
            inst = startsWith(app.AlgorithmDropDown.Value, 'INST ');
            generic = matlab.lang.OnOffSwitchState(~brace && ~inst);
            app.EnforceFluxBoundsCheckBox.Visible = generic;
            app.SearchOptimalFiniteDifferenceStepSizeCheckBox.Visible = generic;
            app.GridLayout10_19.Visible = generic;
            app.GridLayout25_2.Visible = generic;
            app.GridLayout10_17.Visible = generic;
            app.LargeScaleCheckBox.Visible = generic;
            app.IterationSpinner.Enable = matlab.lang.OnOffSwitchState(~brace);
            if brace
                app.GridLayout26.RowHeight = {0, 0, 0, '1x', '1x'};
            else
                app.GridLayout26.RowHeight = {'fit', 'fit', '1x', '1x', '1x'};
            end
        end
    end
end
