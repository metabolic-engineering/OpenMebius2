classdef InstSolverControls
    % Shared by the App Designer and exported RunConfig editors.
    methods (Static)
        function controls = install(app)
            controls.left = openmebius.presentation.batch.InstSolverControls ...
                .optimization(app.GridLayout24,"INST_");
            controls.left.Layout.Row = [5 12];
            controls.left.Layout.Column = 1;
            controls.right = openmebius.presentation.batch.InstSolverControls ...
                .integration(app.GridLayout22_2,"INST_");
            controls.right.Layout.Row = 1;
            controls.right.Layout.Column = 2;
            controls.originalRows = app.GridLayout24.RowHeight;
            controls.refit = [];
        end

        function controls = render(app,controls,view)
            import openmebius.presentation.batch.InstSolverControls
            InstSolverControls.setValues(controls,view.InstOptions);
            if ~isempty(fieldnames(view.InstRefitOptions))
                % Optimization is read-only on inherited batches. Keep the
                % independent refit controls in General with the CI settings.
                if isempty(controls.refit)
                    % The inherited INST algorithm is fixed and supports only
                    % Grid search. Keep all three applicable tabs in view.
                    app.AlgorithmCIDropDown.Items = {'Grid search'};
                    app.TabGroup2.SelectedTab = app.GridsearchTab;
                    app.MonteCarloTab.Parent = [];
                    tab = uitab(app.TabGroup2,'Title','INST refit','Tag','INSTRefitTab');
                    layout = uigridlayout(tab,[2 1],'RowHeight',{240,300}, ...
                        'Padding',[5 5 5 5],'Scrollable','on');
                    refit.left = InstSolverControls.optimization(layout,"INSTRefit_");
                    refit.right = InstSolverControls.integration(layout,"INSTRefit_");
                    controls.refit = refit;
                end
                InstSolverControls.setValues(controls.refit,view.InstRefitOptions);
                InstSolverControls.showMethod(controls.refit,view.Algorithm);
            end
        end

        function view = collect(controls,view)
            view.InstOptions = openmebius.presentation.batch.InstSolverControls.values(controls);
            if ~isempty(controls.refit)
                view.InstRefitOptions = openmebius.presentation.batch.InstSolverControls ...
                    .values(controls.refit);
            end
        end

        function refresh(app,controls,algorithm)
            inst = startsWith(algorithm,"INST ");
            controls.left.Visible = matlab.lang.OnOffSwitchState(inst);
            controls.right.Visible = matlab.lang.OnOffSwitchState(inst);
            app.GridLayout26.Visible = matlab.lang.OnOffSwitchState(~inst);
            for n = 11:16
                app.("GridLayout10_"+n).Visible = matlab.lang.OnOffSwitchState(~inst);
            end
            if inst
                app.GridLayout24.RowHeight = [{'fit',0,'fit','fit'},repmat({'1x'},1,8)];
                openmebius.presentation.batch.InstSolverControls.showMethod(controls,algorithm);
            else
                app.GridLayout24.RowHeight = controls.originalRows;
            end
        end
    end

    methods (Static,Access=private)
        function grid = optimization(parent,prefix)
            import openmebius.presentation.batch.InstSolverControls
            grid = InstSolverControls.grid(parent,9);
            InstSolverControls.heading(grid,1,"INST optimization");
            InstSolverControls.number(grid,2,prefix,"maxFunctionEvaluations","Max function evaluations", ...
                "Limit on objective evaluations per fit.",1);
            InstSolverControls.number(grid,3,prefix,"maxIterations","Max iterations", ...
                "Iteration budget per fit, including the collocation stage.",1);
            InstSolverControls.number(grid,4,prefix,"functionTolerance","Function tolerance", ...
                "Stop when the decrease in weighted RSS is this small.");
            InstSolverControls.number(grid,5,prefix,"stepTolerance","Step tolerance", ...
                "Stopping tolerance for the optimization step.");
            InstSolverControls.number(grid,6,prefix,"optimalityTolerance","Optimality tolerance", ...
                "Stopping tolerance for the gradient.");
            InstSolverControls.number(grid,7,prefix,"constraintTolerance","Constraint tolerance", ...
                "Tolerance for linear flux constraints. Integration accuracy is set separately.");
            check = uicheckbox(grid,'Text','Reject fits worse than the initial point', ...
                'Tag',prefix+"rejectWorseThanInitial");
            check.Layout.Row = 8;
            check.Layout.Column = [1 2];
            grid.UserData.rejectWorseThanInitial = check;
            InstSolverControls.number(grid,9,prefix,"objectiveIncreaseTolerance","RSS increase tolerance", ...
                "Recheck the starting point if the RSS increases by more than this amount.");
        end

        function grid = integration(parent,prefix)
            import openmebius.presentation.batch.InstSolverControls
            grid = InstSolverControls.grid(parent,11);
            InstSolverControls.heading(grid,1,"Time integration");
            InstSolverControls.number(grid,2,prefix,"integrationTolerance","Integration tolerance", ...
                "Absolute tolerance for the change in state values between successive time meshes.",0);
            InstSolverControls.number(grid,3,prefix,"maxIntegrationSteps","Max integration steps", ...
                "Maximum steps across the time course. A larger limit can increase memory and runtime.",1);
            InstSolverControls.number(grid,4,prefix,"maxRefinementLevels","Max refinement levels", ...
                "Maximum refinement levels, including the initial mesh.",2);
            InstSolverControls.heading(grid,5,"Reference check (ode15s)");
            InstSolverControls.number(grid,6,prefix,"referenceRelativeTolerance","Relative tolerance", ...
                "Relative tolerance of the independent final integration.",0);
            InstSolverControls.number(grid,7,prefix,"referenceAbsoluteTolerance","Absolute tolerance", ...
                "Absolute tolerance of the independent final integration.",0);
            InstSolverControls.heading(grid,8,"Solver settings");
            InstSolverControls.number(grid,9,prefix,"maxStepAttempts","Max step attempts", ...
                "Trust-region step attempts per iteration.",1);
            InstSolverControls.number(grid,10,prefix,"maxKrylovDirections","Max Krylov directions", ...
                "Maximum number of directions in the INST Adjoint subproblem.",1);
            InstSolverControls.number(grid,11,prefix,"collocationSteps","Collocation steps", ...
                "Trapezoidal subintervals per measurement interval for INST Collocation.",1);
        end

        function grid = grid(parent,count)
            grid = uigridlayout(parent,[count 2],'ColumnWidth',{'1x',90}, ...
                'RowHeight',repmat({22},1,count),'RowSpacing',5,'ColumnSpacing',5, ...
                'Padding',[0 0 0 0],'UserData',struct());
        end

        function heading(grid,row,title)
            label = uilabel(grid,'Text',title,'FontWeight','bold');
            label.Layout.Row = row;
            label.Layout.Column = [1 2];
        end

        function number(grid,row,prefix,key,title,tip,minimum)
            label = uilabel(grid,'Text',title,'Tooltip',tip);
            label.Layout.Row = row;
            label.Layout.Column = 1;
            field = uieditfield(grid,'numeric','Value',1,'Limits',[0 Inf], ...
                'ValueDisplayFormat','%.8g','Tag',prefix+key,'Tooltip',tip);
            field.Layout.Row = row;
            field.Layout.Column = 2;
            field.UpperLimitInclusive = 'off';
            if nargin >= 7
                if minimum == 0
                    field.LowerLimitInclusive = 'off';
                else
                    field.Value = minimum;
                    field.Limits = [minimum Inf];
                    field.RoundFractionalValues = 'on';
                end
            end
            grid.UserData.(key) = field;
        end

        function showMethod(controls,algorithm)
            for child = controls.right.Children'
                row = child.Layout.Row;
                if row == 10 || row == 11
                    active = (row == 10 && algorithm == "INST Adjoint") || ...
                        (row == 11 && algorithm == "INST Collocation");
                    child.Visible = matlab.lang.OnOffSwitchState(active);
                    controls.right.RowHeight{row} = 22*double(active);
                end
            end
        end

        function setValues(controls,values)
            for grid = [controls.left,controls.right]
                for key = string(fieldnames(grid.UserData))'
                    grid.UserData.(key).Value = values.(key);
                end
            end
        end

        function values = values(controls)
            values = struct;
            for grid = [controls.left,controls.right]
                for key = string(fieldnames(grid.UserData))'
                    values.(key) = grid.UserData.(key).Value;
                end
            end
        end
    end
end
